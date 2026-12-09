import Foundation

/// A view the person types into that is not a text field or a text view, such as the item editor's web view.
///
/// While one holds the keyboard, Edit > Undo and Redo are its own, as they are for a text field.
public protocol TypingSurface: AnyObject {}
