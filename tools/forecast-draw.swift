import Foundation
import Graph
import ImageIO
import Kit
import SwiftUI
import UniformTypeIdentifiers

/// `--draw`: the graph's part of the card at one moment, written to a PNG with no window. It is
/// the caption, the Ceiling chart and the two sentences, on the card's plate over a flat stand-in
/// for the panel's glass, which a picture with no window cannot draw. Scale 2.
extension ForecastTool {
    struct Look {
        var appearance = Appearance(dark: false)
        var twelveHour = false
        var width = CeilingChart.size.width
    }

    /// Draws each account's week at the moment, as the account now holds it, prints its sentences
    /// and the file's path.
    static func draw(_ moment: (at: Date, label: String?, account: String?), named text: String, _ accounts: [[Reading]],
                     look: Look, out: String?) throws {
        let words = TimeWords(timeZone: .current, twelveHour: look.twelveHour, now: moment.at)
        let pictures = accounts.compactMap { AccountNow(account(of: $0), readings: $0.map(sent), asked: nil, words: words).reading?.week.picture }
        guard !pictures.isEmpty else { fail("no week to draw at \(day(moment.at, .current))\n") }
        if out != nil && pictures.count > 1 { fail("--out names one file. Choose the account with --account.\n") }
        let stem = moment.label == nil ? text.replacingOccurrences(of: " ", with: "-").replacingOccurrences(of: ":", with: "") : text
        for picture in pictures {
            let sentences = picture.sentences(in: words)
            let name = stem + (pictures.count > 1 ? "-\(picture.account.rawValue)" : "") + (look.appearance.dark ? "-dark" : "-light")
            let file = out.map { URL(fileURLWithPath: $0) }
                ?? FileManager.default.temporaryDirectory.appending(path: "forecast").appending(path: "\(name).png")
            try MainActor.assumeIsolated {
                try write(picture, words: words, look.appearance, width: look.width, to: file)
            }
            print(sentences.forecast)
            if let record = sentences.record { print(record) }
            print(file.path)
        }
    }

    @MainActor static func write(_ picture: WeekPicture, words: TimeWords, _ appearance: Appearance, width: Double, to file: URL) throws {
        let palette = Palette(appearance)
        let edge = palette.plateEdge
        // The card as the panel lays it out: its corner is the slab's less the slab's padding.
        let plate = RoundedRectangle(cornerRadius: Tokens.Panel.radius - Tokens.Panel.padding, style: .continuous)
        let card = WeekGraph(picture: picture, words: words, palette: palette, width: width)
            .padding(Tokens.Panel.cardPadding)
            .background(plate.fill(Color(palette.plate)))
            .overlay(plate.strokeBorder(LinearGradient(colors: [Color(edge.top), Color(edge.bottom)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .padding(Tokens.Panel.padding)
            .background(Color(palette.standIn))
            .environment(\.colorScheme, appearance.dark ? .dark : .light)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        guard let image = renderer.cgImage else { fail("the picture did not render\n") }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            fail("cannot write \(file.path)\n")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { fail("cannot write \(file.path)\n") }
    }
}
