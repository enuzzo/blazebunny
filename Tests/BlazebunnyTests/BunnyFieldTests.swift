import Testing
@testable import Blazebunny

/// The first-scan field's sprites are hand-drawn text: a typo would shift a row or draw nothing.
@MainActor
@Test func bunnySpritesAreWellFormed() {
    for (name, rows) in BunnyField.sprite {
        #expect(rows.count == BunnyField.tile, "\(name): \(rows.count) rows")
        for (i, row) in rows.enumerated() {
            #expect(row.count == BunnyField.tile, "\(name) row \(i): \(row.count) dots")
            #expect(row.allSatisfy { "#d*+~g.".contains($0) }, "\(name) row \(i): unknown ink")
        }
    }
    for name in Set(BunnyField.pool).union(BunnyField.hoppers).union(["carrot"]) {
        #expect(BunnyField.sprite[name] != nil, "\(name) has no sprite")
    }
}

/// Still (Reduce Motion), every slot is revealed and nothing flickers: two moments give the same field.
@MainActor
@Test func stillFieldDoesNotMove() {
    let cols = BunnyField.maxCols
    let a = BunnyField.frame(cols: cols, t: 1e9, still: true), b = BunnyField.frame(cols: cols, t: 1e9, still: true)
    var lit = 0
    for y in 0..<BunnyField.rows { for x in 0..<cols {
        #expect(a(x, y) == b(x, y))
        if a(x, y) != .off { lit += 1 }
    } }
    #expect(lit > 0)
}
