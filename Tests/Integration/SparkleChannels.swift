import AppKit
import CryptoKit
import Sparkle

@MainActor
final class UpdateProbe: NSObject, SPUUpdaterDelegate {
    let beta: Bool
    var candidate: String?
    var finished = false
    var failure: (any Error)?

    init(beta: Bool) { self.beta = beta }

    func allowedChannels(for updater: SPUUpdater) -> Set<String> { beta ? ["prerelease"] : [] }
    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) { candidate = item.versionString }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        failure = error
        finished = true
    }
}

@main
struct SparkleChannels {
    @MainActor static func main() throws {
        let arguments = CommandLine.arguments
        if arguments[1] == "make-test-key" {
            let privateKey = Curve25519.Signing.PrivateKey()
            try privateKey.rawRepresentation.base64EncodedData().write(
                to: URL(fileURLWithPath: arguments[2]), options: .withoutOverwriting
            )
            print(privateKey.publicKey.rawRepresentation.base64EncodedString())
            return
        }
        let host = Bundle.main
        let probe = UpdateProbe(beta: arguments[1] == "prerelease")
        let driver = SPUStandardUserDriver(hostBundle: host, delegate: nil)
        let updater = SPUUpdater(hostBundle: host, applicationBundle: host, userDriver: driver, delegate: probe)
        try updater.start()
        updater.checkForUpdateInformation()
        let timeout = Date().addingTimeInterval(15)
        while !probe.finished && probe.candidate == nil && Date() < timeout {
            RunLoop.current.run(until: Date().addingTimeInterval(0.025))
        }
        let errorCode = (probe.failure as NSError?)?.code
        let actual = probe.candidate ?? (errorCode == Int(SUError.noUpdateError.rawValue) ? "none" : "error")
        guard actual == arguments[2] else {
            FileHandle.standardError.write(Data("Expected \(arguments[2]); got \(actual) (\(String(describing: probe.failure)))\n".utf8))
            exit(1)
        }
        print("\(arguments[1]): \(actual)")
    }
}
