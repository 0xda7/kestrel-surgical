// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// Entry point: runs every registered suite, prints one ok/FAIL line per
// check, and exits non-zero on any failure — the same contract CI expects.

import Foundation

func runSuite<Case: CheckCase>(_ set: CheckSet<Case>) -> (executed: Int, failed: Int) {
    let instance = set.instance()
    var executed = 0
    var failed = 0
    for check in set.checks {
        executed += 1
        checkFailureLock.lock()
        checkFailures.removeAll()
        checkFailureLock.unlock()
        do {
            try check.run(instance)
            checkFailureLock.lock()
            let failures = checkFailures
            checkFailures.removeAll()
            checkFailureLock.unlock()
            if failures.isEmpty {
                print("ok   \(set.suite).\(check.name)")
            } else {
                failed += 1
                print("FAIL \(set.suite).\(check.name)")
                for failure in failures {
                    print("     [\(set.suite).\(check.name)] \(failure)")
                }
            }
        } catch {
            failed += 1
            print("FAIL \(set.suite).\(check.name)")
            print("     [\(set.suite).\(check.name)] threw: \(error)")
        }
    }
    return (executed, failed)
}

let registry: [CheckSet<SurgeonChecks>] = [
    SurgeonChecks.__checkSet,
    SurgeonChecks.__perfCheckSet,
    SurgeonChecks.__nerModelCheckSet,
    SurgeonChecks.__releaseCheckSet,
    SurgeonChecks.__workspaceCheckSet,
    SurgeonChecks.__caseStoreCheckSet,
    SurgeonChecks.__draftSafetyCheckSet,
    SurgeonChecks.__chromeParityCheckSet,
    SurgeonChecks.__wave1ReviewCheckSet,
    SurgeonChecks.__agentPipelineCheckSet,
        SurgeonChecks.__asrCheckSet,
        SurgeonChecks.__clinicalEntityCheckSet,
        SurgeonChecks.__flowCheckSet,
        SurgeonChecks.__safetyCheckSet,
        SurgeonChecks.__groundTruthCheckSet,
        SurgeonChecks.__agentPacketCheckSet,
        SurgeonChecks.__nerLinkCheckSet,
        SurgeonChecks.__modelManagerCheckSet,
    SurgeonChecks.__endpointClientCheckSet,
        SurgeonChecks.__agentOutputCheckSet,
        SurgeonChecks.__wave2ReviewCheckSet,
        SurgeonChecks.__interlockCheckSet,
        SurgeonChecks.__corpusManagerCheckSet,
        SurgeonChecks.__procedureManagerCheckSet,
        SurgeonChecks.__codingWorkbenchCheckSet,
        SurgeonChecks.__practiceSettingsCheckSet,
        SurgeonChecks.__adminConsoleCheckSet,
        SurgeonChecks.__dataLifecycleCheckSet,
        SurgeonChecks.__licensingCheckSet,
        SurgeonChecks.__phiguardCheckSet,
        SurgeonChecks.__auditCompletenessCheckSet,
        SurgeonChecks.__burnDownCheckSet,
        SurgeonChecks.__hardeningCheckSet,
        SurgeonChecks.__plasticCodingCheckSet,
        SurgeonChecks.__photoGuardCheckSet,
        SurgeonChecks.__deviceRegistryCheckSet,
]

var totalExecuted = 0
var totalFailed = 0
for set in registry {
    let result = runSuite(set)
    totalExecuted += result.executed
    totalFailed += result.failed
}
print("Executed \(totalExecuted) checks, \(totalFailed) failures")
exit(totalFailed == 0 ? 0 : 1)
