//
//  PEPayLoad.swift
//  PushEngage
//
//  Created by Abhishek on 18/02/21.
//

import Foundation
import UIKit

// MARK: - PEPayload
struct PEPayload: Codable {
    package let aps: Aps?
    package let custom: Custom?
    
    enum CodingKeys: String, CodingKey {
        case custom = "pe"
        case aps = "aps"
    }
}

// MARK: - Aps
struct Aps: Codable {
    package let alert: Alert?
    let badge: Int?
    let sound: String?
    let mutableContent, contentAvailable: Int?
    let category, threadID, targetContentID: String?

    enum CodingKeys: String, CodingKey {
        case alert, badge, sound
        case mutableContent = "mutable-content"
        case contentAvailable = "content-available"
        case category
        case threadID = "thread-id"
        case targetContentID = "target-content-id"
    }
}

// MARK: - Alert
struct Alert: Codable {
    package let title, subtitle, body: String?
}

// MARK: - Custom
struct Custom: Codable {
    package let tag, attachmentURL, launchURL: String?
    let isSponsered: Int?
    let postback: AnyCodable?
    let badgeIncrement: Int?
    package let title, body: String?
    let badge: Int?
    let sound, subtitle: String?
    let actionButtons: [ActionButtonInfo]?
    private let additionalDataValues: AdditionalDataValues?
    package let deeplinking: String?

    /// The payload's `ad` object, with every value as a string (see `AdditionalDataValues`).
    package var additionalData: [String: String]? { additionalDataValues?.values }

    enum CodingKeys: String, CodingKey {
        case tag
        case attachmentURL = "att"
        case launchURL = "u"
        case isSponsered = "rf"
        case postback = "pb"
        case badgeIncrement = "bi"
        case title = "t"
        case body = "b"
        case badge = "ba"
        case sound = "s"
        case subtitle = "sb"
        case actionButtons = "ab"
        case deeplinking = "dl"
        case additionalDataValues = "ad"
    }
}

// MARK: - AdditionalDataValues
/// The payload's `ad` object with every value as a string. Most senders only put strings in
/// it, but the HubSpot workflow action passes free JSON, so a value can be a number, boolean,
/// null, list or object. Decoding those as strings used to fail the whole payload, leaving
/// the notification with no tag, link, image or buttons. They now become their JSON text
/// (`5`, `1.5`, `true`, `null`, `["a"]`), as on Android. An `ad` that isn't an object is
/// dropped on its own.
struct AdditionalDataValues: Codable {
    let values: [String: String]?

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: JSONKey.self) else {
            values = nil
            return
        }
        var result: [String: String] = [:]
        for key in container.allKeys {
            if let value = try? container.decode(JSONValue.self, forKey: key) {
                result[key.stringValue] = value.text
            }
        }
        values = result
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(values)
    }
}

private struct JSONKey: CodingKey {
    let stringValue: String
    let intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }
}

/// Any JSON value, to turn a non-string `ad` value back into JSON text.
private enum JSONValue: Codable {
    case string(String)
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case null
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode(Bool.self) {
            // Before the numbers: JSONDecoder doesn't read 0 or 1 as a Bool, nor true as a number.
            self = .bool(value)
        } else if let value = try? container.decode(Int64.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .null: try container.encodeNil()
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    /// The value as it would read in the JSON: a string as is, anything else as JSON text.
    var text: String {
        switch self {
        case .string(let value):
            return value
        case .bool(let value):
            return value ? "true" : "false"
        case .int(let value):
            return String(value)
        case .double(let value):
            // A whole number reads as one ("2", not "2.0"), as on Android.
            if value.rounded() == value, abs(value) < 1e15 {
                return String(Int64(value))
            }
            return String(value)
        case .null:
            return "null"
        case .array, .object:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            guard let data = try? encoder.encode(self) else { return "" }
            return String(decoding: data, as: UTF8.self)
        }
    }
}

// MARK: - ActionButtonInfo
struct ActionButtonInfo: Codable {
    package let id, text: String
    
    enum CodingKeys: String, CodingKey {
        case id = "a"
        case text = "b"
    }
}

@objcMembers
public class CustomUIModel: NSObject {
    
    public var title: String
    public var body: String
    public var image: UIImage?
    public var buttons: [CustomUIButtons]?
    
    init(title: String,
         body: String,
         image: UIImage?,
         buttons: [CustomUIButtons]?) {
        self.title = title
        self.body = body
        self.image = image
        self.buttons = buttons
    }
    
}

@objcMembers
public class CustomUIButtons: NSObject {
    
    public var text: String
    public var id: String
    
     init(text: String,
          id: String) {
        self.text = text
        self.id = id
    }
}
