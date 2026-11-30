import AppKit

enum StudioImport {
  static func send(_ model: URL, to pid: pid_t) throws -> Bool {
    // The macOS 2.9 launcher treats lowercase ".3mf" as a new project window.
    // Its model importer accepts ".3MF" and chooses geometry-only import when
    // project/model settings are absent. Address the chosen window's process.
    let event = NSAppleEventDescriptor(
      eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenDocuments),
      targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
      returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
    )
    let list = NSAppleEventDescriptor.list()
    list.insert(NSAppleEventDescriptor(fileURL: model), at: 1)
    event.setParam(list, forKeyword: AEKeyword(keyDirectObject))
    do {
      let reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 90)
      let code = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value ?? 0
      if code != 0 { throw NSError(domain: NSOSStatusErrorDomain, code: Int(code)) }
      return true
    } catch let error as NSError where error.code == Int(errAETimeout) {
      // The target may still be importing. Avoid a second send on a slow model.
      return false
    }
  }
}
