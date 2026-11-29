from __future__ import annotations

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from cutover import (
    InvalidPhaseTransition,
    MigrationPhase,
    advance_phase,
    broker_url_for_phase,
    can_decommission_old_broker,
)

OLD = "redis://old-broker:6379/0"
NEW = "redis://elasticache-endpoint:6379/0"


def test_parallel_phase_still_uses_old_broker():
    assert broker_url_for_phase(MigrationPhase.PARALLEL, OLD, NEW) == OLD


def test_cutover_phase_uses_new_broker():
    assert broker_url_for_phase(MigrationPhase.CUTOVER, OLD, NEW) == NEW


def test_draining_phase_uses_new_broker():
    assert broker_url_for_phase(MigrationPhase.DRAINING, OLD, NEW) == NEW


def test_cannot_decommission_before_draining():
    assert can_decommission_old_broker(MigrationPhase.CUTOVER, old_broker_queue_depth=0) is False


def test_cannot_decommission_with_tasks_still_queued():
    assert can_decommission_old_broker(MigrationPhase.DRAINING, old_broker_queue_depth=3) is False


def test_can_decommission_once_drained_and_empty():
    assert can_decommission_old_broker(MigrationPhase.DRAINING, old_broker_queue_depth=0) is True


def test_normal_forward_progression_is_allowed():
    phase = MigrationPhase.PARALLEL
    phase = advance_phase(phase, MigrationPhase.CUTOVER)
    phase = advance_phase(phase, MigrationPhase.DRAINING)
    phase = advance_phase(phase, MigrationPhase.DECOMMISSIONED)

    assert phase == MigrationPhase.DECOMMISSIONED


def test_rollback_from_cutover_to_parallel_is_allowed():
    assert advance_phase(MigrationPhase.CUTOVER, MigrationPhase.PARALLEL) == MigrationPhase.PARALLEL


def test_skipping_draining_is_rejected():
    with pytest.raises(InvalidPhaseTransition):
        advance_phase(MigrationPhase.CUTOVER, MigrationPhase.DECOMMISSIONED)


def test_transition_from_terminal_state_is_rejected():
    with pytest.raises(InvalidPhaseTransition):
        advance_phase(MigrationPhase.DECOMMISSIONED, MigrationPhase.PARALLEL)
