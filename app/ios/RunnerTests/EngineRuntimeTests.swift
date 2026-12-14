import Foundation
import XCTest
@testable import Runner

final class EngineRuntimeTests: XCTestCase {
  private let digest = String(repeating: "0", count: 64)

  private func previousManifest(nodeVersion: String = "24.20.0") -> RuntimeManifest {
    RuntimeManifest(
      schema: 1,
      runtimeVersion: "ios-previous",
      dshVersion: "0.2.2-rc.1",
      nodeVersion: nodeVersion,
      files: [
        "node_modules/@deepseek-ai/dsh/lib/bin.js",
        "runtime/ohos/preload.mjs",
        "runtime/ohos/process/index.mjs",
        "runtime/ohos/process/sandbox.mjs",
        "runtime/ohos/lifecycle/index.mjs",
        "runtime/ohos/capabilities/index.mjs",
        "runtime/bridge/dsh-go-bridge/lib/index.js",
        "runtime/ohos/process/child-process.mjs",
      ].map { RuntimeFile(path: $0, size: 1, sha256: digest) })
  }

  private func temporaryInstaller() throws -> (RuntimeInstaller, URL) {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: base) }
    return (RuntimeInstaller(base: base), base)
  }

  func testInstalledRuntimePredatingNewEntriesRemainsReadable() throws {
    let (installer, base) = try temporaryInstaller()
    try JSONEncoder().encode(previousManifest()).write(to: base.appendingPathComponent("installed.json"))

    let installed = try installer.installed()

    XCTAssertEqual(installed?.runtimeVersion, "ios-previous")
  }

  func testCurrentBundleStillRequiresEveryLaunchEntry() {
    XCTAssertThrowsError(try previousManifest(nodeVersion: "24.22.1").validated()) { error in
      let failure = error as? EngineFailure
      XCTAssertEqual(failure?.code, "ios_manifest_invalid")
      XCTAssertTrue(failure?.message.contains("运行时缺少固定启动入口") == true)
    }
  }

  func testInstalledRuntimeStillRejectsUnsafePaths() throws {
    let (installer, base) = try temporaryInstaller()
    var manifest = previousManifest()
    manifest = RuntimeManifest(
      schema: manifest.schema,
      runtimeVersion: manifest.runtimeVersion,
      dshVersion: manifest.dshVersion,
      nodeVersion: manifest.nodeVersion,
      files: manifest.files + [RuntimeFile(path: "../escape", size: 1, sha256: digest)])
    try JSONEncoder().encode(manifest).write(to: base.appendingPathComponent("installed.json"))

    XCTAssertThrowsError(try installer.installed()) { error in
      XCTAssertEqual((error as? EngineFailure)?.code, "ios_manifest_invalid")
    }
  }
}
