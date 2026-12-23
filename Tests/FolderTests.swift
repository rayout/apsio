import Foundation
import ImageIO
import UniformTypeIdentifiers

extension CoreTests {
    static func folderTests(in directory: URL) async throws {
        let store = Store(directory: directory)
        let model = Session(store: store, catalog: []) { _, _ in }
        let legacy = Data(#"{"color":"lilac","symbol":"🎨"}"#.utf8)
        try check("Чтение оформления из предыдущей версии",
                  try JSONDecoder().decode(FolderStyle.self, from: legacy) == FolderStyle(color: .lilac, symbol: "🎨"))
        try check("Все иллюстрации имеют уникальные имена", Set(FolderIcon.allCases.map(\.title)).count == 16)
        let automatic = FolderStyle(artwork: .preset(.artSpace))
        let fixed = FolderStyle(color: .sky, artwork: .preset(.artSpace))
        try check("Палитра коллекции следует всем акцентам", Accent.allCases.allSatisfy {
            automatic.resolvedAccent($0) == $0 && fixed.resolvedAccent($0) == .sky
        })
        try check("Авто не записывает текущий цвет в папку",
                  try JSONDecoder().decode(FolderStyle.self, from: JSONEncoder().encode(automatic)).color == nil)
        model.createFolder()
        model.draft = "Студия"
        model.decoration.color = .lime
        model.selectIcon(.preset(.artWork))
        model.selectIcon(symbol: "a🧑🏽‍💻")
        try check("Составной символ заменяет рисунок и сохраняет цвет",
                  model.decoration == FolderStyle(color: .lime, symbol: "🧑🏽‍💻"))
        model.selectIcon(.preset(.artDesign))
        model.submit()
        guard let id = model.selection else { throw Issue("Папка не создана") }
        let saved = model.layout
        let png = URL(fileURLWithPath: "docs/assets/apsio.png")
        model.begin(.rename(id))
        model.importPicture(png)
        let pending = model.importingPicture
        model.submit()
        try check("Нельзя сохранить незавершённый импорт", model.editing != nil && model.layout == saved)
        model.cancel()
        model.begin(.rename(id))
        await pending?.value
        try check("Поздний ответ не меняет новый черновик", model.decoration == saved.styles?[id] && model.notice == nil)
        model.importPicture(URL(string: "https://example.invalid/image.png")!)
        await model.importingPicture?.value
        try check("Сетевые адреса не читаются", model.notice?.key == .invalidPicture && model.layout == saved)
        try rejects("Папка вместо изображения") { _ = try FolderPicture(file: directory) }

        let sparse = directory.appendingPathComponent("large.png")
        try Data().write(to: sparse)
        let handle = try FileHandle(forWritingTo: sparse)
        try handle.truncate(atOffset: 32_000_001)
        try handle.close()
        model.importPicture(sparse)
        await model.importingPicture?.value
        try check("Ограничение размера до декодирования", model.notice?.key == .largePicture && model.layout == saved)

        let original = try Data(contentsOf: png)
        let picture = try FolderPicture(file: png)
        try check("Прозрачные значки по умолчанию видны целиком", !picture.fill && !picture.png.isEmpty)
        guard let image = CGImageSourceCreateWithData(picture.png as CFData, nil),
              let small = CGImageSourceCreateImageAtIndex(image, 0, nil)
        else { throw Issue("Повреждён PNG") }
        try check("Миниатюра укладывается в 192 пикселя", small.width <= FolderPicture.side && small.height == small.width)
        try rejects("Большая картинка внутри копии отклоняется") {
            let item = try JSONSerialization.data(withJSONObject: ["png": (original + Data(count: 160_000)).base64EncodedString(), "fill": true])
            _ = try JSONDecoder().decode(FolderPicture.self, from: item)
        }
        try rejects("Повреждённая картинка внутри копии отклоняется") {
            let item = Data(#"{"png":"d3Jvbmc=","fill":false}"#.utf8)
            _ = try JSONDecoder().decode(FolderPicture.self, from: item)
        }
        try rejects("Одновременный символ и рисунок недопустимы") {
            var next = saved
            try next.decorate(id, FolderStyle(symbol: "🎨", artwork: .preset(.artDesign)))
            try next.validate()
        }

        let file = directory.appendingPathComponent("private-name.jpg")
        let fixture = URL(fileURLWithPath: "docs/assets/grid.jpg")
        guard let input = CGImageSourceCreateWithURL(fixture as CFURL, nil),
              let bitmap = CGImageSourceCreateImageAtIndex(input, 0, nil),
              let writer = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw Issue("Нет тестового изображения") }
        let tag = "apsio-test-owner"
        let metadata: [CFString: Any] = [kCGImagePropertyOrientation: 6,
                                        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: tag]]
        CGImageDestinationAddImage(writer, bitmap, metadata as CFDictionary)
        guard CGImageDestinationFinalize(writer) else { throw Issue("Нет тестового JPEG") }
        model.importPicture(file)
        await model.importingPicture?.value
        try FileManager.default.removeItem(at: file)
        guard case .picture(let imported) = model.decoration.artwork,
              let source = CGImageSourceCreateWithData(imported.png as CFData, nil),
              let result = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Issue("Ошибка импорта JPEG") }
        try check("Учтена ориентация EXIF", result.height == FolderPicture.side && result.width < result.height)
        try check("Чужие метаданные не переходят в значок", imported.png.range(of: Data(tag.utf8)) == nil &&
                  CGImageSourceCopyPropertiesAtIndex(source, 0, nil).map { ($0 as NSDictionary)[kCGImagePropertyTIFFDictionary] == nil } == true)
        model.submit()
        let copy = try model.layout.backup()
        let restarted = Session(store: store, catalog: []) { _, _ in }
        try check("Значок переживает удаление файла и новую сессию",
                  restarted.layout.styles?[id]?.artwork == .picture(imported) && !restarted.locked)
        try check("Переносимая копия хранит только миниатюру",
                  !String(decoding: copy, as: UTF8.self).contains(file.lastPathComponent) &&
                  restarted.restore(copy) && restarted.layout == model.layout)
        restarted.begin(.dissolve(id))
        restarted.submit()
        try check("Расформирование папки убирает миниатюру", restarted.layout.styles?[id] == nil)
        restarted.history(redo: false)
        try check("Отмена расформирования возвращает миниатюру", restarted.layout == model.layout)
    }
}
