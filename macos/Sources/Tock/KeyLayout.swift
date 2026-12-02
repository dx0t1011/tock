enum KeyKind {
    case regular, space, enter, delete, modifier, function
}

struct KeyInfo {
    var x: Float
    var row: Int
    var col: Int
    var kind: KeyKind
    var isTyping: Bool
}

/// Физическое положение клавиш Mac: нужно для стерео, рук маскота и нот. Буквы не определяем.
enum KeyLayout {
    private static let table: [KeyInfo] = build()
    private static let unknown = KeyInfo(x: 0.5, row: 1, col: 6, kind: .function, isTyping: false)

    static func info(_ code: Int) -> KeyInfo {
        table.indices.contains(code) ? table[code] : unknown
    }

    private static func build() -> [KeyInfo] {
        var t = [KeyInfo](repeating: unknown, count: 128)

        let rows: [[Int]] = [
            [50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24],
            [12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 42],
            [0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39],
            [6, 7, 8, 9, 11, 45, 46, 43, 47, 44],
        ]
        let offsets: [Float] = [0, 1.5, 1.75, 2.25]
        for (row, codes) in rows.enumerated() {
            for (col, code) in codes.enumerated() {
                t[code] = KeyInfo(x: (offsets[row] + Float(col) + 0.5) / 15, row: row, col: col, kind: .regular, isTyping: true)
            }
        }

        t[49] = KeyInfo(x: 0.45, row: 4, col: 6, kind: .space, isTyping: true)
        t[36] = KeyInfo(x: 0.93, row: 2, col: 12, kind: .enter, isTyping: false)
        t[76] = KeyInfo(x: 0.98, row: 3, col: 13, kind: .enter, isTyping: false)
        t[51] = KeyInfo(x: 0.95, row: 0, col: 13, kind: .delete, isTyping: false)
        t[117] = KeyInfo(x: 0.98, row: 0, col: 13, kind: .delete, isTyping: false)

        let modifiers: [(Int, Float)] = [(56, 0.07), (60, 0.92), (59, 0.1), (62, 0.9), (58, 0.17), (61, 0.75), (55, 0.27), (54, 0.67), (57, 0.05), (63, 0.02)]
        for (code, x) in modifiers {
            t[code] = KeyInfo(x: x, row: 3, col: 0, kind: .modifier, isTyping: false)
        }

        let others: [(Int, Float)] = [(48, 0.05), (53, 0.03), (123, 0.84), (125, 0.9), (126, 0.9), (124, 0.96)]
        for (code, x) in others {
            t[code] = KeyInfo(x: x, row: 3, col: 12, kind: .regular, isTyping: false)
        }

        let functionRow = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]
        for (i, code) in functionRow.enumerated() {
            t[code] = KeyInfo(x: 0.08 + Float(i) * 0.075, row: 0, col: i, kind: .function, isTyping: false)
        }
        return t
    }

    /// Нота пентатоники по месту клавиши: выше ряд и правее — выше звук. В ней нет фальшивых сочетаний.
    static func note(for info: KeyInfo) -> Int {
        let pentatonic = [0, 2, 4, 7, 9]
        let degree = info.col + (3 - min(info.row, 3)) * 2
        return min(84, 48 + (degree / 5) * 12 + pentatonic[degree % 5])
    }
}
