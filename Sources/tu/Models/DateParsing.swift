import Foundation

func dateAndHour(from date: Date) -> (date: String, hour: Int) {
    let cal = Calendar.current
    let comps = cal.dateComponents([.year, .month, .day, .hour], from: date)
    guard let y = comps.year, let m = comps.month, let d = comps.day, let h = comps.hour else {
        return ("", 0)
    }
    return (String(format: "%04d-%02d-%02d", y, m, d), h)
}
