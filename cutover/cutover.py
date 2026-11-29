"""Zero-downtime broker cutover logic.

Models the decision of which broker URL a Celery worker should use during a
phased migration from a self-managed Redis instance to AWS ElastiCache,
without ever treating both the old and new broker as simultaneously
"active" for the same worker — that would risk the same task being picked
up twice, once from each queue.

The real migration this mirrors:

1. PARALLEL       ElastiCache is provisioned and reachable, but every
                   worker still points at the old broker. No traffic on
                   the new one yet — this phase exists purely to prove
                   connectivity before anything depends on it.
2. CUTOVER         Workers (via a rolling deploy) switch to ElastiCache,
                   during a low-traffic window. The old broker keeps
                   running, untouched.
3. DRAINING        Nothing new is enqueued on the old broker, but it's
                   left running so whatever was already queued or
                   in-flight when the cutover happened finishes normally.
4. DECOMMISSIONED  Only once the old broker's queue is confirmed empty.

Rollback at any point before DECOMMISSIONED is just reverting the phase —
the old broker was never torn down, so there's nothing to rebuild.
"""
from __future__ import annotations

from enum import Enum


class MigrationPhase(str, Enum):
    PARALLEL = "parallel"
    CUTOVER = "cutover"
    DRAINING = "draining"
    DECOMMISSIONED = "decommissioned"


class InvalidPhaseTransition(Exception):
    """Raised when a phase change would skip a required step — e.g. going
    straight from CUTOVER to DECOMMISSIONED without draining the old
    broker's queue first.
    """


_ALLOWED_TRANSITIONS: dict[MigrationPhase, set[MigrationPhase]] = {
    MigrationPhase.PARALLEL: {MigrationPhase.CUTOVER},
    MigrationPhase.CUTOVER: {MigrationPhase.DRAINING, MigrationPhase.PARALLEL},  # rollback
    MigrationPhase.DRAINING: {MigrationPhase.DECOMMISSIONED, MigrationPhase.CUTOVER},  # rollback
    MigrationPhase.DECOMMISSIONED: set(),  # terminal
}


def broker_url_for_phase(
    phase: MigrationPhase, old_broker_url: str, new_broker_url: str
) -> str:
    """Returns the broker URL workers should connect to for a given phase.

    Only PARALLEL still points at the old broker. From CUTOVER onward,
    every worker uses the new broker; the old one is kept running solely
    to let already-queued work finish, never to receive new work again.
    """
    if phase == MigrationPhase.PARALLEL:
        return old_broker_url
    return new_broker_url


def can_decommission_old_broker(phase: MigrationPhase, old_broker_queue_depth: int) -> bool:
    """A decommission is safe only once both signals agree: the migration
    has reached DRAINING *and* the old broker's queue has actually hit
    zero. Neither signal alone is sufficient — phase without a confirmed
    empty queue would risk dropping in-flight work; queue depth without
    the right phase could mean a transient dip, not real completion.
    """
    return phase == MigrationPhase.DRAINING and old_broker_queue_depth == 0


def advance_phase(current: MigrationPhase, target: MigrationPhase) -> MigrationPhase:
    """Validates and performs a phase transition.

    Raises InvalidPhaseTransition for any transition not explicitly
    allowed, including skipping DRAINING entirely.
    """
    if target not in _ALLOWED_TRANSITIONS[current]:
        raise InvalidPhaseTransition(f"cannot go from {current} to {target} directly")
    return target
