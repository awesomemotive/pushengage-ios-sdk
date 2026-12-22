//
//  AsyncResultOperation.swift
//  PushEngage
//
//  Created by Abhishek on 31/03/21.
//

import Foundation

package class AsyncResultOperation<Success, Failure>: AsyncOperation, @unchecked Sendable where Failure: Error {

    private let resultLock = NSLock()
    private var isResultClaimed = false

    private(set) var result: Result<Success, Failure>? {
        didSet {
            guard let result = result else {return}
            onResult?(result)
        }
    }

    package var onResult: ((_ result: Result<Success, Failure>) -> Void)?

    package override func finish() {
        guard !isCancelled else { return super.finish() }
        fatalError("Make use of finish(with:) instead to ensure a result")
    }

    private func claimResult() -> Bool {
        resultLock.lock()
        defer { resultLock.unlock() }
        guard !isResultClaimed else { return false }
        isResultClaimed = true
        return true
    }

    func finish(with result: Result<Success, Failure>) {
        guard claimResult() else { return }
        self.result = result
        super.finish()
    }

    package override func cancel() {
        fatalError("Make use of cancel(with:) instead to ensure a result")
    }

    func cancel(with error: Failure) {
        guard claimResult() else { return }
        self.result = .failure(error)
        super.cancel()
        if isExecuting {
            super.finish()
        }
    }
}

extension AsyncResultOperation: ChainedOperationOutputProviding {
    var output: Any? {
        do {
            return try result?.get()
        } catch let failure {
            guard let failureError  = failure as? PEError else {
                return nil
            }
            switch failureError {
            case .sponseredfailWithContent(let attachmentString?, let networkService):
                return (attachmentString, networkService)
            default:
                return nil
            }
        }
    }
}
