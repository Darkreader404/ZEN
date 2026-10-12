#!/usr/bin/env swift
// Mechanically resize the supplied artwork onto a white square for macOS icons.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum IconError: Error, CustomStringConvertible {
    case message(String)
    var description: String {
        switch self { case .message(let value): return value }
    }
}

func generateIcon(source: URL, destination: URL) throws {
    guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
        throw IconError.message("Could not read the logo at \(source.path).")
    }

    let fileManager = FileManager.default
    let workDirectory = fileManager.temporaryDirectory
        .appendingPathComponent("ZEN-icon-\(UUID().uuidString)", isDirectory: true)
    let iconSet = workDirectory.appendingPathComponent("AppIcon.iconset", isDirectory: true)
    try fileManager.createDirectory(at: iconSet, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: workDirectory) }

    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let pixels = points * scale
            guard let context = CGContext(
                data: nil, width: pixels, height: pixels,
                bitsPerComponent: 8, bytesPerRow: pixels * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                throw IconError.message("Could not render the \(pixels)-pixel icon.")
            }

            let side = CGFloat(pixels)
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            context.interpolationQuality = .high
            let ratio = min(side / CGFloat(image.width), side / CGFloat(image.height))
            let width = CGFloat(image.width) * ratio
            let height = CGFloat(image.height) * ratio
            context.draw(image, in: CGRect(
                x: (side - width) / 2, y: (side - height) / 2,
                width: width, height: height
            ))

            let suffix = scale == 2 ? "@2x" : ""
            let file = iconSet.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
            guard let rendered = context.makeImage(),
                  let writer = CGImageDestinationCreateWithURL(
                    file as CFURL, UTType.png.identifier as CFString, 1, nil
                  ) else {
                throw IconError.message("Could not write \(file.lastPathComponent).")
            }
            CGImageDestinationAddImage(writer, rendered, nil)
            guard CGImageDestinationFinalize(writer) else {
                throw IconError.message("Could not finish \(file.lastPathComponent).")
            }
        }
    }

    try fileManager.createDirectory(
        at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
    )
    let iconTool = Process()
    iconTool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    iconTool.arguments = ["--convert", "icns", "--output", destination.path, iconSet.path]
    try iconTool.run()
    iconTool.waitUntilExit()
    guard iconTool.terminationStatus == 0 else {
        throw IconError.message("iconutil failed with status \(iconTool.terminationStatus).")
    }
    print("Generated app icon: \(destination.path)")
}

do {
    guard CommandLine.arguments.count == 3 else {
        throw IconError.message("Usage: swift scripts/generate-app-icon.swift Assets/ZENLogo.png Assets/AppIcon.icns")
    }
    try generateIcon(
        source: URL(fileURLWithPath: CommandLine.arguments[1]),
        destination: URL(fileURLWithPath: CommandLine.arguments[2])
    )
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
