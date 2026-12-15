func check(_ value: Bool, _ label: String) {
    guard value else { fatalError("Community preset validation failed: " + label) }
}
let decode = JSONDecoder()
let encoder = JSONEncoder()
for value in YadaCommunityPreset.examples {
    check(value.isValid, "built-in " + value.id)
    let data = try encoder.encode(value)
    let recovered = try decode.decode(YadaCommunityPreset.self, from: data)
    check(recovered.isValid && recovered.theme == value.theme && recovered.sizes == value.sizes, "round trip")
}
for (schema, id, name, theme, sizes) in [
    (0, "a", "A", "f1", [1]),
    (1, "../a", "A", "f1", [1]),
    (1, "a", "A", "remoteCode", [1]),
    (1, "a", "A", "f1", [1, 1]),
    (1, "a", "A", "f1", [4]),
    (1, "a", " A", "f1", [1]),
    (1, "a", "", "f1", [1]),
] {
    check(!YadaCommunityPreset(schema: schema, id: id, name: name, theme: theme, sizes: sizes).isValid, "reject invalid package")
}
print("PASS: community preset codec, allowed themes, identifiers and size compatibility")
