//
//  ObjCTypeParser.swift
//  BreakDumper
//
//  Minimal but practical Objective-C type-encoding parser. Turns the raw
//  runtime encodings ("v16@0:8", "i24@0:8i16", @"NSString", {CGRect=...})
//  into human-readable C type strings and reconstructed method signatures.
//
//  This is the same job class-dump does. It is not exhaustive for exotic
//  encodings, but covers every common Foundation/UIKit/PrivateFramework case.
//

import Foundation

enum ObjCTypeParser {

    // MARK: - Single type decoding

    /// Decode one type encoding into a C-ish type string.
    static func cType(from encoding: String) -> String {
        guard !encoding.isEmpty else { return "id" }
        var idx = encoding.startIndex
        let out = parse(&idx, encoding)
        return out.isEmpty ? "id" : out
    }

    /// Split a full method encoding into its ordered type tokens.
    /// e.g. "i24@0:8i16" -> ["int", "id", "SEL", "int"]
    static func tokens(_ encoding: String) -> [String] {
        var out: [String] = []
        var idx = encoding.startIndex
        while idx < encoding.endIndex {
            let start = idx
            let t = parse(&idx, encoding)
            // consume trailing byte-offset digits
            while idx < encoding.endIndex, encoding[idx].isNumber {
                idx = encoding.index(after: idx)
            }
            if idx == start {
                idx = encoding.index(after: idx)
                continue
            }
            out.append(t)
        }
        return out
    }

    // MARK: - Method signatures

    /// Rebuild an ObjC method declaration from its encoding + selector.
    /// e.g. ("v24@0:8@16", "setName:") -> "(void)setName:(id)arg1"
    static func methodSignature(encoding: String, selector: String) -> String {
        let ts = tokens(encoding)
        let ret = ts.first ?? "void"

        guard selector.contains(":") else {
            return "(\(ret))\(selector)"
        }

        // tokens[0]=return [1]=self [2]=_cmd [3...]=arguments
        let args: [String] = ts.count > 3 ? Array(ts[3...]) : []
        let comps = selector.components(separatedBy: ":")
        var result = "(\(ret))"
        var argIndex = 0

        for (i, comp) in comps.enumerated() {
            if i == comps.count - 1 {
                if !comp.isEmpty { result += comp }
                break
            }
            let type = argIndex < args.count ? args[argIndex] : "id"
            result += comp + ":(\(type))arg\(argIndex + 1)"
            argIndex += 1
        }
        return result
    }

    // MARK: - Properties

    /// Decode a property attribute string into an @property declaration body.
    /// e.g. "T@\"NSString\",C,N,V_name" -> "(nonatomic, copy) NSString *name"
    static func propertyDeclaration(attributes: String, name: String) -> String {
        var typeEncoding = "id"
        var attrs: [String] = []

        for comp in attributes.components(separatedBy: ",") {
            if comp.hasPrefix("T") {
                typeEncoding = String(comp.dropFirst())
            } else if comp == "R" {
                attrs.append("readonly")
            } else if comp == "C" {
                attrs.append("copy")
            } else if comp == "&" {
                attrs.append("strong")
            } else if comp == "W" {
                attrs.append("weak")
            } else if comp == "N" {
                attrs.append("nonatomic")
            }
        }

        var ctype = cType(from: typeEncoding)
        // Object types must be pointers where the encoding omitted it.
        if typeEncoding.hasPrefix("@") && !ctype.hasSuffix("*") && ctype != "id"
            && !ctype.contains("block") {
            ctype += " *"
        }

        let attrString = attrs.isEmpty ? "" : "(\(attrs.joined(separator: ", ")))\n"
        return "\(attrString)\(ctype) \(name)"
    }

    // MARK: - Core recursive parser

    private static func parse(_ idx: inout String.Index, _ s: String) -> String {
        // skip qualifiers: const/in/out/inout/oneway/bycopy/byref
        while idx < s.endIndex, "rnNoORV".contains(s[idx]) {
            idx = s.index(after: idx)
        }
        guard idx < s.endIndex else { return "id" }

        let ch = s[idx]
        idx = s.index(after: idx)

        switch ch {
        case "v": return "void"
        case "c": return "char"
        case "C": return "unsigned char"
        case "s": return "short"
        case "S": return "unsigned short"
        case "i": return "int"
        case "I": return "unsigned int"
        case "l": return "long"
        case "L": return "unsigned long"
        case "q": return "long long"
        case "Q": return "unsigned long long"
        case "f": return "float"
        case "d": return "double"
        case "D": return "long double"
        case "B": return "BOOL"
        case "*": return "char *"
        case ":": return "SEL"
        case "#": return "Class"
        case "?": return "void *"
        case "%": return "NSError *"
        case "^":
            let inner = parse(&idx, s)
            return inner.hasSuffix("*") ? "\(inner) *" : "\(inner) *"
        case "@":
            return parseObject(&idx, s)
        case "{":
            return parseStruct(&idx, s)
        case "(":
            return parseUnion(&idx, s)
        case "[":
            var num = ""
            while idx < s.endIndex, s[idx].isNumber {
                num.append(s[idx]); idx = s.index(after: idx)
            }
            let inner = parse(&idx, s)
            if idx < s.endIndex, s[idx] == "]" { idx = s.index(after: idx) }
            return "\(inner)[\(num)]"
        case "b":
            var num = ""
            while idx < s.endIndex, s[idx].isNumber {
                num.append(s[idx]); idx = s.index(after: idx)
            }
            return "unsigned int /* bitfield \(num) */"
        default:
            return "id"
        }
    }

    private static func parseObject(_ idx: inout String.Index, _ s: String) -> String {
        if idx < s.endIndex, s[idx] == "?" {
            idx = s.index(after: idx)
            return "id /* block */"
        }
        if idx < s.endIndex, s[idx] == "\"" {
            idx = s.index(after: idx)
            var name = ""
            while idx < s.endIndex, s[idx] != "\"" {
                name.append(s[idx]); idx = s.index(after: idx)
            }
            if idx < s.endIndex { idx = s.index(after: idx) }
            return name.isEmpty ? "id" : "\(name) *"
        }
        return "id"
    }

    private static func parseStruct(_ idx: inout String.Index, _ s: String) -> String {
        var depth = 1
        var name = ""
        var collecting = true
        while idx < s.endIndex {
            let c = s[idx]
            if c == "=" { collecting = false }
            else if c == "{" { depth += 1 }
            else if c == "}" {
                depth -= 1
                if depth == 0 { idx = s.index(after: idx); break }
            } else if collecting {
                name.append(c)
            }
            idx = s.index(after: idx)
        }
        return name.isEmpty ? "struct ?" : "struct \(name)"
    }

    private static func parseUnion(_ idx: inout String.Index, _ s: String) -> String {
        var depth = 1
        var name = ""
        var collecting = true
        while idx < s.endIndex {
            let c = s[idx]
            if c == "=" { collecting = false }
            else if c == "(" { depth += 1 }
            else if c == ")" {
                depth -= 1
                if depth == 0 { idx = s.index(after: idx); break }
            } else if collecting {
                name.append(c)
            }
            idx = s.index(after: idx)
        }
        return name.isEmpty ? "union ?" : "union \(name)"
    }
}
