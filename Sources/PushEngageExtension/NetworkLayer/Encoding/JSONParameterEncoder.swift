//
//  JSONParameterEncoder.swift
//  PushEngage
//
//  Created by Abhishek on 17/02/21.
//

import Foundation

struct JSONParameterEncoder {

    static func encode<T: Codable>(urlRequest: inout URLRequest,
                                   with object: T)  throws {
        do {
            let jsonData = try JSONEncoder().encode(object.self)
            urlRequest.httpBody = jsonData
        } catch {
            throw PEError.encodingFailed
        }
    }
    
    static func encode(urlRequest: inout URLRequest,
                       for parameter: Parameters) throws {
        // Host apps pass these dictionaries (attributes, identify fields,
        // alerts). JSONSerialization raises an Objective-C exception, which
        // Swift cannot catch, for NaN or infinite numbers and other non-JSON
        // values, so check first: a bad value fails this call instead of
        // terminating the app.
        guard JSONSerialization.isValidJSONObject(parameter) else {
            throw PEError.encodingFailed
        }
        do {
            let jsonData = try JSONSerialization.data(withJSONObject: parameter, options: .prettyPrinted)
            urlRequest.httpBody = jsonData
        } catch {
            throw PEError.encodingFailed
        }
    }
    
}
