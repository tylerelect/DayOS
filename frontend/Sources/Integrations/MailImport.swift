#if os(macOS)
import Foundation
import DayCore

private struct MailItem: Decodable, Sendable { let id: String; let account: String; let title: String; let body: String; let sender: String; let date: String }

enum MailImport {
    /// Read-only, explicit capture. Apple Mail must be open and the OS must grant Automation.
    @concurrent static func read() async throws -> [Record] {
        let script = #"""
        const mail = Application('Mail');
        const out = [];
        const cutoff = Date.now() - 14 * 86400000;
        for (const account of mail.accounts().slice(0, 30)) {
          if (out.length >= 300) break;
          const label = account.name();
          for (const box of account.mailboxes().slice(0, 200)) {
            if (out.length >= 300) break;
            const name = box.name();
            if (!/^(inbox|sent|sent mail|sent items)$/i.test(name)) continue;
            const messages = box.messages.whose({dateReceived: {_greaterThan: new Date(cutoff)}})();
            for (const m of messages.slice(0, 100)) {
              if (out.length >= 300) break;
              const id = m.messageId() || String(m.id());
              out.push({id: id, account: label, title: (m.subject() || '(no subject)').slice(0, 240), body: (m.content() || '').slice(0, 10000), sender: (m.sender() || '').slice(0, 1000), date: m.dateReceived().toISOString()});
            }
          }
        }
        JSON.stringify(out);
        """#
        let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); process.arguments = ["-l", "JavaScript", "-e", script]
        let output = Pipe(); process.standardOutput = output; process.standardError = FileHandle.nullDevice
        try process.run()
        var data = Data()
        while let chunk = try output.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
            if data.count + chunk.count > 16_000_000 {
                process.terminate(); output.fileHandleForReading.closeFile(); process.waitUntilExit()
                throw AppError(message: "Mail import exceeded the safe batch limit.")
            }
            data.append(chunk)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw AppError(message: "Mail import failed. Open Mail and grant DayOS permission in Privacy & Security → Automation.") }
        let items = try JSONDecoder().decode([MailItem].self, from: data)
        return items.map { item in Record(id: Capture.stableID("mail", item.account + "|" + item.id), kind: "source", title: String(item.title.prefix(240)), body: "From: \(item.sender.prefix(1000))\n\n\(item.body.prefix(10000))", source: String(("Apple Mail: " + item.account).prefix(240)), created: item.date) }
    }
}
#endif
