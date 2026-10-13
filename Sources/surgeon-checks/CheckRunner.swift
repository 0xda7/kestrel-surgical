// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// The product's own zero-dependency check runner. Clean-room implementation:
// nothing from the Kestrel Engineer engine's GPL harness is copied — the
// deterministic core must be verifiable without any GPL code crossing the
// product boundary (ADR-003).

import Foundation

/// Base class for check suites. Suites are plain classes; the deterministic
/// core has no actor requirements.
open class CheckCase {
    public init() {}
}

/// One named check: a closure over a strongly-typed suite instance.
public struct Check<Case: CheckCase> {
    public let name: String
    public let run: (Case) throws -> Void
    public init(name: String, run: @escaping (Case) throws -> Void) {
        self.name = name
        self.run = run
    }
}

/// One suite of checks plus the factory for its instance.
public struct CheckSet<Case: CheckCase> {
    public let suite: String
    public let instance: () -> Case
    public let checks: [Check<Case>]
    public init(suite: String, instance: @escaping () -> Case, checks: [Check<Case>]) {
        self.suite = suite
        self.instance = instance
        self.checks = checks
    }
}

/// Per-check failure accumulation. XCT-style assertions append human-readable
/// lines; the runner turns any non-empty list into one FAIL entry.
var checkFailures: [String] = []
let checkFailureLock = NSLock()

func recordFailureText(_ message: String) {
    checkFailureLock.lock()
    checkFailures.append(message)
    checkFailureLock.unlock()
}

/// Thrown by `XCTUnwrap`; caught per-check by the runner.
public struct CheckAssertionError: Error, CustomStringConvertible {
    public let message: String
    public var description: String { message }
}

// MARK: - Assertions (XCTest-compatible names, minimal surface)
//
// Autoclosures are throws-capable, matching XCTest: a throwing argument
// records a failure instead of forcing every call site into do/catch.

private func evaluated<T>(_ expression: @autoclosure () throws -> T,
                          _ what: String, _ message: String,
                          _ file: StaticString, _ line: UInt) -> T? {
    do {
        return try expression()
    } catch {
        recordFailureText("\(what): argument threw \"\(error)\" \(suffix(message)) (\(file):\(line))")
        return nil
    }
}

public func XCTFail(_ message: String = "", file: StaticString = #fileID, line: UInt = #line) {
    recordFailureText("XCTFail \(suffix(message)) (\(file):\(line))")
}

public func XCTAssertTrue(_ expression: @autoclosure () throws -> Bool, _ message: String = "",
                          file: StaticString = #fileID, line: UInt = #line) {
    if evaluated(try expression(), "XCTAssertTrue failed", message, file, line) != true {
        recordFailureText("XCTAssertTrue failed \(suffix(message)) (\(file):\(line))")
    }
}

public func XCTAssertFalse(_ expression: @autoclosure () throws -> Bool, _ message: String = "",
                           file: StaticString = #fileID, line: UInt = #line) {
    if evaluated(try expression(), "XCTAssertFalse failed", message, file, line) == true {
        recordFailureText("XCTAssertFalse failed \(suffix(message)) (\(file):\(line))")
    }
}

public func XCTAssertNil(_ expression: @autoclosure () throws -> Any?, _ message: String = "",
                         file: StaticString = #fileID, line: UInt = #line) {
    guard let optional: Any? = evaluated(try expression(), "XCTAssertNil failed", message, file, line) else { return }
    if !isBoxedNil(optional) {
        recordFailureText("XCTAssertNil failed \(suffix(message)) (\(file):\(line))")
    }
}

/// True when the value is a nil boxed inside an Optional (`.some(.none)`) —
/// the shape Any? boxing produces from a typed nil. Direct `== nil` cannot
/// see through the box; a Mirror can.
private func isBoxedNil(_ value: Any) -> Bool {
    let mirror = Mirror(reflecting: value)
    return mirror.displayStyle == .optional && mirror.children.isEmpty
}

public func XCTAssertEqual<T: Equatable>(_ a: @autoclosure () throws -> T?, _ b: @autoclosure () throws -> T?,
                                         _ message: String = "",
                                         file: StaticString = #fileID, line: UInt = #line) {
    guard let lhs = evaluated(try a(), "XCTAssertEqual failed", message, file, line),
          let rhs = evaluated(try b(), "XCTAssertEqual failed", message, file, line) else { return }
    if lhs != rhs {
        recordFailureText("XCTAssertEqual failed: \"\(lhs)\" is not equal to \"\(rhs)\" \(suffix(message)) (\(file):\(line))")
    }
}

public func XCTAssertEqual(_ a: @autoclosure () throws -> Double, _ b: @autoclosure () throws -> Double,
                           accuracy: Double, _ message: String = "",
                           file: StaticString = #fileID, line: UInt = #line) {
    guard let lhs = evaluated(try a(), "XCTAssertEqual failed", message, file, line),
          let rhs = evaluated(try b(), "XCTAssertEqual failed", message, file, line) else { return }
    if abs(lhs - rhs) > accuracy {
        recordFailureText("XCTAssertEqual failed: \"\(lhs)\" is not equal to \"\(rhs)\" ± \(accuracy) \(suffix(message)) (\(file):\(line))")
    }
}

public func XCTAssertNotEqual<T: Equatable>(_ a: @autoclosure () throws -> T?, _ b: @autoclosure () throws -> T?,
                                            _ message: String = "",
                                            file: StaticString = #fileID, line: UInt = #line) {
    guard let lhs = evaluated(try a(), "XCTAssertNotEqual failed", message, file, line),
          let rhs = evaluated(try b(), "XCTAssertNotEqual failed", message, file, line) else { return }
    if lhs == rhs {
        recordFailureText("XCTAssertNotEqual failed: \"\(lhs)\" equals \"\(rhs)\" \(suffix(message)) (\(file):\(line))")
    }
}

public func XCTAssertLessThan<T: Comparable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T,
                                             _ message: String = "",
                                             file: StaticString = #fileID, line: UInt = #line) {
    guard let lhs = evaluated(try a(), "XCTAssertLessThan failed", message, file, line),
          let rhs = evaluated(try b(), "XCTAssertLessThan failed", message, file, line) else { return }
    if !(lhs < rhs) {
        recordFailureText("XCTAssertLessThan failed: \"\(lhs)\" is not less than \"\(rhs)\" \(suffix(message)) (\(file):\(line))")
    }
}

public func XCTAssertLessThanOrEqual<T: Comparable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T,
                                                    _ message: String = "",
                                                    file: StaticString = #fileID, line: UInt = #line) {
    guard let lhs = evaluated(try a(), "XCTAssertLessThanOrEqual failed", message, file, line),
          let rhs = evaluated(try b(), "XCTAssertLessThanOrEqual failed", message, file, line) else { return }
    if !(lhs <= rhs) {
        recordFailureText("XCTAssertLessThanOrEqual failed: \"\(lhs)\" is not less than or equal to \"\(rhs)\" \(suffix(message)) (\(file):\(line))")
    }
}

public func XCTAssertGreaterThanOrEqual<T: Comparable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T,
                                                       _ message: String = "",
                                                       file: StaticString = #fileID, line: UInt = #line) {
    guard let lhs = evaluated(try a(), "XCTAssertGreaterThanOrEqual failed", message, file, line),
          let rhs = evaluated(try b(), "XCTAssertGreaterThanOrEqual failed", message, file, line) else { return }
    if !(lhs >= rhs) {
        recordFailureText("XCTAssertGreaterThanOrEqual failed: \"\(lhs)\" is not greater than or equal to \"\(rhs)\" \(suffix(message)) (\(file):\(line))")
    }
}

public func XCTAssertThrowsError<T>(_ expression: @autoclosure () throws -> T, _ message: String = "",
                                    file: StaticString = #fileID, line: UInt = #line,
                                    _ errorHandler: (Error) -> Void = { _ in }) {
    do {
        _ = try expression()
        recordFailureText("XCTAssertThrowsError failed: no error thrown \(suffix(message)) (\(file):\(line))")
    } catch {
        errorHandler(error)
    }
}

@discardableResult
public func XCTUnwrap<T>(_ expression: @autoclosure () throws -> T?, _ message: String = "",
                         file: StaticString = #fileID, line: UInt = #line) throws -> T {
    guard let value = try expression() else {
        throw CheckAssertionError(message: "XCTUnwrap failed \(suffix(message)) (\(file):\(line))")
    }
    return value
}

private func suffix(_ message: String) -> String {
    message.isEmpty ? "" : "- \(message)"
}
