// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// Mission 1.3 — the structural undo/redo stack. The semantics live in
// SurgeonKit so the gate can hold them to their word; the app layer
// only pushes snapshots and bridges the stack onto macOS's UndoManager
// (so ⌘Z/⌘⇧Z and the Edit menu behave like every other Mac app).
//
// Doctrine notes that shaped this type:
// - undo is never destructive: redo lives until a NEW change forks the
//   timeline (the classic truncation rule — pinned by check);
// - the stack is bounded — an old past is evicted oldest-first, and an
//   evicted past is still reachable through the case's version history
//   (CaseStore), so bounded ≠ lost;
// - pure and deterministic: same pushes, same undos, same answers.

/// A bounded undo/redo timeline over arbitrary equatable snapshots.
/// `push` records a new state (truncating any redo tail); `undo` and
/// `redo` move the cursor without dropping anything until a new push
/// forks the timeline.
public struct ScribeHistory<State: Equatable> {
    /// Snapshots, oldest first; the cursor is the current state's index.
    private(set) var states: [State] = []
    /// Index into `states` of the current state (-1 = nothing recorded).
    private(set) var cursor: Int = -1

    /// The maximum number of remembered states. Pushing past it evicts
    /// the OLDEST state — undo depth is capped, never memory growth.
    public let capacity: Int

    public init(capacity: Int = 100) {
        precondition(capacity >= 1, "an undo history must remember at least one state")
        self.capacity = capacity
    }

    /// The current state, if any was ever pushed.
    public var current: State? {
        guard states.indices.contains(cursor) else { return nil }
        return states[cursor]
    }

    public var canUndo: Bool { cursor > 0 }
    public var canRedo: Bool { cursor >= 0 && cursor + 1 < states.count }

    /// Record a state change. A push after undos truncates the redo
    /// tail (the fork rule); a push equal to the current state is a
    /// no-op — re-recording the present never shoves the past around.
    /// - Returns: true when the stack changed.
    @discardableResult
    public mutating func push(_ state: State) -> Bool {
        if let now = current, now == state { return false }
        // Truncate the redo tail, then append.
        if cursor >= 0, cursor + 1 < states.count {
            states.removeSubrange((cursor + 1)...)
        }
        states.append(state)
        cursor = states.count - 1
        if states.count > capacity {
            states.removeFirst(states.count - capacity)
        }
        cursor = states.count - 1
        return true
    }

    /// Step back one state. Returns the restored state, or nil at the
    /// timeline's start (undo past the first recorded change is a no-op,
    /// never a crash, never a guess).
    public mutating func undo() -> State? {
        guard canUndo else { return nil }
        cursor -= 1
        return current
    }

    /// Step forward one state (after an undo). Nil when there is no
    /// redo tail left.
    public mutating func redo() -> State? {
        guard canRedo else { return nil }
        cursor += 1
        return current
    }

    /// Reset the timeline (a new case opened — the old case's past
    /// belongs to its version history, not to this stack).
    public mutating func reset() {
        states = []
        cursor = -1
    }
}
