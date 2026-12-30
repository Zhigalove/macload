import Foundation

public enum L10n {
    /// Returns true only when the user's primary system language is Russian.
    /// All other languages fall back to English.
    public static let isRussian: Bool = isRussianLocale(Locale.preferredLanguages.first)

    public static func isRussianLocale(_ identifier: String?) -> Bool {
        guard let first = identifier?.lowercased() else {
            return false
        }
        return first == "ru" || first.hasPrefix("ru-") || first.hasPrefix("ru_")
    }

    public static var statusNormal: String { isRussian ? "Норма" : "Normal" }
    public static var statusElevated: String { isRussian ? "Нагрузка" : "Elevated" }
    public static var statusCritical: String { isRussian ? "Максимум" : "Max" }

    public static var ram: String { isRussian ? "ОЗУ" : "RAM" }
    public static var swapUnused: String { isRussian ? "Не используется" : "Unused" }
    public static var gigabytesUnit: String { isRussian ? "ГБ" : "GB" }

    public static func diskFree(_ available: String) -> String {
        isRussian ? "Свободно \(available)" : "\(available) free"
    }

    public static func diskUsedOfTotal(_ used: String, _ total: String) -> String {
        isRussian ? "\(used) из \(total)" : "\(used) of \(total)"
    }

    public static var launchAtLogin: String { isRussian ? "Автозапуск" : "Launch at Login" }
    public static var launchAtLoginError: String {
        isRussian
            ? "Не удалось включить — перемести приложение в «Программы»"
            : "Couldn't update — move MacLoad to Applications first"
    }
    public static var quit: String { isRussian ? "Выйти" : "Quit" }

    public static var menuBarMode: String { isRussian ? "Строка меню" : "Menu bar" }
    public static var menuBarModeIcon: String { isRussian ? "Спидометр" : "Gauge" }
    public static var menuBarModeText: String { isRussian ? "Подробно" : "Detailed" }
}
