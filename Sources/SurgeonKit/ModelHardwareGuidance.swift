// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// Mission 2.4 — honest VRAM/RAM guidance. The Model Manager never lists
// a model nakedly: every entry's guidance is computed against the
// machine the surgeon is actually holding, and when a model is
// impractical on that machine the guidance SAYS SO. The sentences are
// English core vocabulary, check-pinned data (the engine-refusal
// doctrine) — they carry numbers the gate verifies, not chrome.

/// The machine the guidance reasons against. Injectable: the app passes
/// `current()`, checks pass fixed fixtures.
public struct HostMachineProfile: Sendable, Equatable {
    /// Physical RAM in bytes (ProcessInfo.physicalMemory for the app).
    public let physicalRAMBytes: UInt64
    /// Logical CPU core count.
    public let cpuCoreCount: Int
    /// Human-readable GPU name for the guidance sentence.
    public let gpuName: String
    /// Whether this machine's GPU can serve llama-class LLM inference
    /// at all. Honest per platform: Apple silicon's unified-memory GPU
    /// can; Intel Macs' discrete AMD GPUs cannot — llama-class runtimes
    /// dropped their AMD-GPU backends on macOS, so those machines run
    /// LLMs on the CPU whether or not a Metal GPU is present.
    public let gpuUsableForLLM: Bool

    public init(physicalRAMBytes: UInt64, cpuCoreCount: Int, gpuName: String, gpuUsableForLLM: Bool) {
        self.physicalRAMBytes = physicalRAMBytes
        self.cpuCoreCount = cpuCoreCount
        self.gpuName = gpuName
        self.gpuUsableForLLM = gpuUsableForLLM
    }

    /// The real machine, probed honestly: RAM and cores from ProcessInfo
    /// (facts the OS reports), and the GPU verdict from the platform —
    /// compiled arch, because it is the honest discriminator: Apple
    /// silicon GPUs serve llama-class inference; Intel Mac GPUs do not
    /// (runtimes dropped AMD-GPU backends on macOS), so an Intel Mac is
    /// a CPU-only machine for LLMs no matter what Metal version it
    /// reports. This product's practice hardware is exactly that class
    /// (verified on the reference machine: 2019 MacBook Pro, 8-core
    /// Intel i9, 32 GB, AMD Radeon Pro 5500M — Metal 3 on paper, CPU-only
    /// for LLMs in practice).
    public static func current() -> HostMachineProfile {
        #if arch(arm64)
        let gpuName = "Apple GPU (unified memory)"
        let usable = true
        #else
        let gpuName = "Intel/AMD discrete GPU — not usable for LLM inference on macOS"
        let usable = false
        #endif
        return HostMachineProfile(
            physicalRAMBytes: ProcessInfo.processInfo.physicalMemory,
            cpuCoreCount: ProcessInfo.processInfo.activeProcessorCount,
            gpuName: gpuName,
            gpuUsableForLLM: usable)
    }
}

/// The honest per-entry verdict, with the sentence that states it.
public enum ModelRunVerdict: String, Sendable, Equatable {
    /// Fits comfortably and runs at useful speed on this machine.
    case practical
    /// Fits, but runs slowly on this machine — the sentence must say
    /// why (CPU-only) so the operator chooses with eyes open.
    case slowButWorkable
    /// Does not fit this machine honestly (RAM-bound). The sentence
    /// must say the model is impractical here, never merely list it.
    case impractical
}

/// One entry's guidance against one machine: the verdict plus the
/// sentence carrying the numbers it rests on.
public struct ModelRunGuidance: Sendable, Equatable {
    public let verdict: ModelRunVerdict
    public let detail: String

    public init(verdict: ModelRunVerdict, detail: String) {
        self.verdict = verdict
        self.detail = detail
    }
}

extension ModelCatalogEntry {

    /// Honest run guidance for this entry on `profile`.
    ///
    /// The RAM law: the working set (pinned in the catalog as file
    /// bytes + serving overhead) must fit in what the machine can
    /// actually give inference — macOS keeps ~2 GiB for itself, and
    /// serving needs another 20% of what remains (KV cache, context,
    /// the runtime). A model over that bar is IMPRACTICAL and the
    /// sentence says so; under it on a CPU-only machine the verdict is
    /// slow-but-workable, never "practical", and the sentence says
    /// CPU-only explicitly.
    public func guidance(for profile: HostMachineProfile) -> ModelRunGuidance {
        let workingSetGiB = Double(estimatedRAMBytes) / 1_073_741_824
        let ramGiB = Double(profile.physicalRAMBytes) / 1_073_741_824
        let diskGiB = Double(totalByteCount) / 1_073_741_824
        // What inference may honestly claim: total RAM minus the OS's
        // ~2 GiB, then 80% of that for serving headroom.
        let inferenceBudgetBytes = (Double(profile.physicalRAMBytes) - 2.0 * 1_073_741_824) * 0.8

        switch kind {
        case .nerClassifier:
            // The classifier runs in this product's own process on the
            // CPU — the question is only whether it fits at all.
            if Double(physicalHeadroom(profile)) <= 1.0 {
                return ModelRunGuidance(
                    verdict: .impractical,
                    detail: "Impractical on this machine: needs about \(String(format: "%.1f", workingSetGiB)) GiB of RAM against \(String(format: "%.0f", ramGiB)) GiB installed — it does not fit. Do not download it here.")
            }
            return ModelRunGuidance(
                verdict: .practical,
                detail: "Practical on this machine: a \(String(format: "%.0f", workingSetGiB)) GiB CPU working set against \(String(format: "%.0f", ramGiB)) GiB of RAM — runs on the CPU, light and local.")

        case .instructLLM:
            if Double(estimatedRAMBytes) > inferenceBudgetBytes {
                return ModelRunGuidance(
                    verdict: .impractical,
                    detail: "Impractical on this machine: a \(String(format: "%.1f", workingSetGiB)) GiB working set needs more RAM than this machine can spare for inference (\(String(format: "%.0f", ramGiB)) GiB installed, and the OS keeps some) — it would swap or refuse. Do not download it here; it cannot run usefully.")
            }
            if profile.gpuUsableForLLM {
                return ModelRunGuidance(
                    verdict: .practical,
                    detail: "Practical on this machine: about \(String(format: "%.1f", workingSetGiB)) GiB of unified memory against \(String(format: "%.0f", ramGiB)) GiB installed; the GPU (\(profile.gpuName)) serves llama-class models.")
            }
            return ModelRunGuidance(
                verdict: .slowButWorkable,
                detail: "Slow but workable on this machine: this Mac has \(profile.gpuName), so inference is CPU-ONLY on \(profile.cpuCoreCount) cores — expect single-digit tokens per second at 7B-class, not chat speed. It fits (about \(String(format: "%.1f", workingSetGiB)) GiB working set against \(String(format: "%.0f", ramGiB)) GiB of RAM, \(String(format: "%.1f", diskGiB)) GiB on disk), but plan for slow generation.")
        }
    }

    /// The classifier's RAM fit ratio (>1 means it fits).
    private func physicalHeadroom(_ profile: HostMachineProfile) -> Double {
        Double(profile.physicalRAMBytes) / Double(max(estimatedRAMBytes, 1))
    }
}
