import Testing

/// The suites that type into a real window that is never shown, one at a time: two windows that take keys together
/// interfere with each other's keyboard.
@Suite(.serialized) enum RealWindowTests {}
