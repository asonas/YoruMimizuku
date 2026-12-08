/// The "@handle" to show after an author's name, or `nil` when the name already
/// is the handle: an author with no display name is shown by handle, so naming
/// both would print it twice.
public func handleCaption(name: String, handle: String) -> String? {
    name == handle ? nil : "@\(handle)"
}
