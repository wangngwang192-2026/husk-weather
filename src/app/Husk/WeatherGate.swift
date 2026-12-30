// SPDX-License-Identifier: GPL-2.0-or-later
import SwiftUI
import LocalAuthentication

struct WeatherGateView<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @State private var unlocked = WeatherGateState.isUnlocked
    @Environment(\.scenePhase) private var phase
    var body: some View {
        ZStack {
            if unlocked { content() } else { WeatherHomeView { authenticate() } }
        }
        .onChange(of: phase) { p in
            if p == .active { unlocked = WeatherGateState.isUnlocked }
        }
    }
    private func authenticate() {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else { return }
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "查看天气详情") { ok, _ in
            DispatchQueue.main.async {
                if ok { WeatherGateState.unlock(); unlocked = true }
            }
        }
    }
}

enum WeatherGateState {
    private static var until: Date?
    static var isUnlocked: Bool { (until ?? .distantPast) > Date() }
    static func unlock() { until = Date().addingTimeInterval(3600) }
}

struct WeatherHomeView: View {
    var onDoubleTapBottom: () -> Void
    @State private var data: WeatherData?
    @State private var failed = false
    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(red:0.16,green:0.42,blue:0.78), Color(red:0.45,green:0.72,blue:0.95)], startPoint:.top, endPoint:.bottom).ignoresSafeArea()
            ScrollView {
                VStack(alignment:.leading, spacing:18) {
                    Text("西安").font(.system(size:34, weight:.semibold)).foregroundColor(.white)
                    if let d = data {
                        Text("\(Int(d.current.temperature_2m.rounded()))°").font(.system(size:96, weight:.thin)).foregroundColor(.white)
                        Text(weatherText(d.current.weather_code)).font(.title3).foregroundColor(.white)
                        Text("最高 \(Int(d.daily.temperature_2m_max.first ?? 0))°  最低 \(Int(d.daily.temperature_2m_min.first ?? 0))°").foregroundColor(.white.opacity(0.9))
                        card {
                            Text("逐小时预报").font(.headline)
                            ScrollView(.horizontal, showsIndicators:false) {
                                HStack(spacing:18) {
                                    ForEach(hourlyItems(d), id:\.0) { h in
                                        VStack(spacing:8){ Text(h.0); Text(weatherIcon(h.2)); Text("\(Int(h.1.rounded()))°").bold() }
                                    }
                                }
                            }
                        }
                        card {
                            Text("七天预报").font(.headline)
                            ForEach(Array(d.daily.time.enumerated()), id:\.offset) { i, day in
                                HStack{
                                    Text(i==0 ? "今天" : String(day.suffix(5))).frame(width:70, alignment:.leading)
                                    Text(weatherIcon(d.daily.weather_code[i]))
                                    Spacer()
                                    Text("\(Int(d.daily.temperature_2m_min[i]))° — \(Int(d.daily.temperature_2m_max[i]))°")
                                }.padding(.vertical,4)
                                if i < d.daily.time.count-1 { Divider() }
                            }
                        }
                    } else if failed {
                        Text("天气加载失败，下拉重试").foregroundColor(.white)
                        Button("重新加载") { Task { await load() } }.foregroundColor(.white)
                    } else {
                        ProgressView().tint(.white).padding(.top,40)
                    }
                    Spacer(minLength:90)
                }.padding(24)
            }
            .refreshable { await load() }
            VStack(spacing:5) {
                ForEach(0..<3, id:\.self) { _ in
                    Capsule().fill(Color.white.opacity(0.55)).frame(width:56, height:4)
                }
            }
            .frame(maxWidth:.infinity).padding(.vertical,18)
            .contentShape(Rectangle())
            .onTapGesture(count:2) { onDoubleTapBottom() }
        }
        .task { await load() }
    }
    private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment:.leading, spacing:12){ c() }
            .foregroundColor(.white).padding(16)
            .background(Color.white.opacity(0.18)).cornerRadius(18)
    }
    private func hourlyItems(_ d: WeatherData) -> [(String,Double,Int)] {
        let now = d.current.time
        var out:[(String,Double,Int)] = []
        for i in d.hourly.time.indices where d.hourly.time[i] >= now {
            out.append((String(d.hourly.time[i].suffix(5)), d.hourly.temperature_2m[i], d.hourly.weather_code[i]))
            if out.count >= 24 { break }
        }
        return out
    }
    private func load() async {
        failed = false
        let url = URL(string:"https://api.open-meteo.com/v1/forecast?latitude=34.3416&longitude=108.9398&current=temperature_2m,weather_code&hourly=temperature_2m,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=Asia%2FShanghai&forecast_days=7")!
        do {
            let (raw, _) = try await URLSession.shared.data(from:url)
            data = try JSONDecoder().decode(WeatherData.self, from:raw)
        } catch { failed = data == nil }
    }
}

struct WeatherData: Decodable {
    struct Current: Decodable { let time:String; let temperature_2m:Double; let weather_code:Int }
    struct Hourly: Decodable { let time:[String]; let temperature_2m:[Double]; let weather_code:[Int] }
    struct Daily: Decodable { let time:[String]; let weather_code:[Int]; let temperature_2m_max:[Double]; let temperature_2m_min:[Double] }
    let current:Current; let hourly:Hourly; let daily:Daily
}

func weatherText(_ c:Int) -> String {
    switch c {
    case 0: return "晴"
    case 1,2: return "多云"
    case 3: return "阴"
    case 45,48: return "雾"
    case 51,53,55,56,57: return "毛毛雨"
    case 61,63,65,66,67,80,81,82: return "雨"
    case 71,73,75,77,85,86: return "雪"
    case 95,96,99: return "雷阵雨"
    default: return "多云"
    }
}
func weatherIcon(_ c:Int) -> String {
    switch c {
    case 0: return "☀️"
    case 1,2: return "🌤️"
    case 3: return "☁️"
    case 45,48: return "🌫️"
    case 71,73,75,77,85,86: return "❄️"
    case 95,96,99: return "⛈️"
    default: return "🌧️"
    }
}
