//
//  PEOperations.swift
//  PushEngage
//
//  Created by Abhishek on 01/04/21.
//

import Foundation
import UniformTypeIdentifiers
import UserNotifications

// MARK: - Download operation is create in operation Queue for future depenceny and it make api call sync

@available(iOS 10.0, *)
package typealias DownloadOperationInput = (attachmentString: String?,
                                           contentToModifiy: UNMutableNotificationContent,
                                           networkService: NetworkRouterType)

@available(iOS 10.0, *)
package final class DownloadAttachmentOperation: ChainedAsyncResultOperation<DownloadOperationInput, String, PEError>, @unchecked Sendable {
    
    package init(inputValue: DownloadOperationInput? = nil) {
        super.init(input: inputValue)
    }

    package override func main() {
        guard let input = input, let attachmentString = input.attachmentString else {
            self.cancel()
            return
        }
        guard URL(string: attachmentString)?.scheme?.lowercased() == "https" else {
            PELogger.error(className: String(describing: DownloadAttachmentOperation.self),
                           message: "Attachment skipped: only https URLs are downloaded — \(attachmentString)")
            self.cancel()
            return
        }
        let networkService = input.networkService
        networkService.requestDownload(.getImage(attachmentString)) { [weak self] result in
            guard let self = self, !self.isCancelled else { return }
            switch result {
            case .success(let result):
                do {
                    try self.updateAttactment(content: input.contentToModifiy,
                                              attachmentString: attachmentString,
                                              urlName: result.0,
                                              response: result.1)
                    PELogger.info(className: String(describing: DownloadAttachmentOperation.self),
                                  message: "updated-attachements")
                    self.finish(with: .success("updated-attachements"))
                    
                } catch let error {
                    PELogger.error(className: String(describing: DownloadAttachmentOperation.self),
                                   message: error.localizedDescription)
                    self.finish(with: .failure(.underlying(error: error)))
                    
                }
            case.failure(let error):
                PELogger.error(className: String(describing: DownloadAttachmentOperation.self),
                               message: error.errorDescription ?? "")
                self.finish(with: .failure(.underlying(error: error)))
            }
        }
    }
    
    static func sanitizedAttachmentFilename(_ suggested: String?) -> String {
        let fallback = "attachment"
        guard let suggested, !suggested.isEmpty else { return fallback }
        let last = (suggested as NSString).lastPathComponent
        if last.isEmpty || last == "." || last == ".." || last.contains("/") {
            return fallback
        }
        return last
    }

    static func attachmentOptions(for response: URLResponse) -> [AnyHashable: Any]? {
        guard let mimeType = response.mimeType, let type = UTType(mimeType: mimeType),
              type.conforms(to: .image) || type.conforms(to: .audiovisualContent) else {
            return nil
        }
        return [UNNotificationAttachmentOptionsTypeHintKey: type.identifier]
    }

    private func updateAttactment(content: UNMutableNotificationContent,
                                  attachmentString: String,
                                  urlName: URL, response: URLResponse)  throws {
        
        let tempDirectoryUrl = FileManager.default.temporaryDirectory
        var attachmentIdString = UUID().uuidString + urlName.lastPathComponent
        if let suggestedFilename = response.suggestedFilename {
            attachmentIdString = UUID().uuidString + Self.sanitizedAttachmentFilename(suggestedFilename)
        }
        
        let tempFileUrl = tempDirectoryUrl.appendingPathComponent(attachmentIdString)
        try FileManager.default.moveItem(at: urlName, to: tempFileUrl)
        let attachment = try UNNotificationAttachment(identifier: attachmentString,
                                                      url: tempFileUrl,
                                                      options: Self.attachmentOptions(for: response))
        content.attachments.append(attachment)
    }
    
    package override final func cancel() {
        input?.networkService.cancel()
        cancel(with: .cancelled)
    }
}

// MARK: - SponseredNotifictaionOperation is create in operation Queue for future depenceny and it make api call sync

@available(iOS 10.0, *)
package typealias SponseredNotificationInput = (previousAttachment: String?,
                                               mutableContent: UNMutableNotificationContent,
                                               notificationLifeCycle: NotificationLifeCycleServiceType,
                                               network: NetworkRouterType,
                                               notification: PENotification)
@available(iOS 10.0, *)
package final class SponseredNotifictaionOperation: ChainedAsyncResultOperation<SponseredNotificationInput,
                                                                         DownloadOperationInput,
                                                                         PEError>, @unchecked Sendable {
    
    package init(input: SponseredNotificationInput) {
        super.init(input: input)
    }

    package override func main() {
        guard let input = input else {
            self.cancel()
            PELogger.debug(className: String(describing: SponseredNotifictaionOperation.self),
                           message: "input is not avialable please check and update properly.")
            return
        }
        input.notificationLifeCycle.withRetrysponseredNotification(with: input.notification) { [weak self] result in
            switch result {
            case .success(let response):
                let links = response.launchURL ?? ""
                let icon = response.icon
                let body = response.body
                let title = response.title
                let tag = response.tag
                input.mutableContent.title = title ?? ""
                input.mutableContent.body = body ?? ""
                input.mutableContent.userInfo[userInfo:
                                     PayloadConstants.custom]?.updateValue(links,
                                                               forKey: PayloadConstants.launchUrlKey)
                input.mutableContent.userInfo[userInfo: PayloadConstants.custom]?[string: PayloadConstants.tag] = tag
                
                if let sponseredID = response.sponseredActionButton?.first?.slabel {
                    input.mutableContent.userInfo[userInfo: PayloadConstants.custom]?
                        .updateValue([["a": sponseredID,
                                       "b": sponseredID]],
                                     forKey: PayloadConstants.actionButton)
                    PECoreServices.getUserDefaults().setsponseredID(id: sponseredID)
                }
                PELogger.info(className: String(describing: SponseredNotifictaionOperation.self),
                              message: "content updated with sponsered")
                
                // if successfull then download input will be the associated value for the success case.
                
                self?.finish(with: .success((icon, input.mutableContent, input.network)))
            case .failure(let error):
                PELogger.error(className: String(describing: SponseredNotifictaionOperation.self),
                               message: "\(error) cascading with result provided")
                self?.finish(with: .failure(.sponseredfailWithContent(attachmentString: input.previousAttachment, networkService: input.network)))
            }
        }
    }
    
    package override final func cancel() {
        input?.notificationLifeCycle.cancelled()
        cancel(with: .cancelled)
    }
}
