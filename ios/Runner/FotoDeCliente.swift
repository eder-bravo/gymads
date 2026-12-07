import Foundation
import ImageIO
import UniformTypeIdentifiers

enum FotoDeCliente {
  static func jpeg(archivo: URL, ladoMaximo: Int, calidad: Double) -> Data? {
    guard ladoMaximo > 0, (0...1).contains(calidad),
      let fuente = CGImageSourceCreateWithURL(archivo as CFURL, nil),
      let imagen = CGImageSourceCreateThumbnailAtIndex(fuente, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: ladoMaximo,
      ] as CFDictionary)
    else {
      return nil
    }

    let datos = NSMutableData()
    guard let destino = CGImageDestinationCreateWithData(
      datos as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil
    ) else {
      return nil
    }
    CGImageDestinationAddImage(destino, imagen, [
      kCGImageDestinationLossyCompressionQuality: calidad
    ] as CFDictionary)
    return CGImageDestinationFinalize(destino) ? datos as Data : nil
  }
}
