//
//  Six.swift
//  NucleantFM
//

/// Six of something, one for each operator, kept in place: no array, so a
/// voice holds its operators itself and playing makes nothing.
struct Six<Element> {
    var first: Element
    var second: Element
    var third: Element
    var fourth: Element
    var fifth: Element
    var sixth: Element

    init(repeating element: Element) {
        first = element
        second = element
        third = element
        fourth = element
        fifth = element
        sixth = element
    }

    subscript(index: Int) -> Element {
        get {
            switch index {
            case 0: first
            case 1: second
            case 2: third
            case 3: fourth
            case 4: fifth
            default: sixth
            }
        }
        _modify {
            switch index {
            case 0: yield &first
            case 1: yield &second
            case 2: yield &third
            case 3: yield &fourth
            case 4: yield &fifth
            default: yield &sixth
            }
        }
    }
}

extension Six: Sendable where Element: Sendable {}
