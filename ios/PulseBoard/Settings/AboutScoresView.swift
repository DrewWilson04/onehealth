import SwiftUI
import PulseKit

struct AboutScoresView: View {
    var body: some View {
        List {
            Section {
                Text("\(PulseKitConfig.appName) computes its own estimates from raw data every device shares through Apple Health (heart rate, HRV, resting heart rate, sleep, steps, workouts). They are not the same as — and not comparable to — WHOOP Recovery/Strain, Garmin Body Battery or Oura Readiness.")
            }
            Section("Readiness (0–100)") {
                Text("Each morning starts from your HRV and resting heart rate, compared with your own last 30 days, plus last night's sleep.")
                Text("From there it moves all day. Training lowers it by how hard it was for you, then that fades over 24 to 48 hours. Time awake lowers it slowly. Carbs and protein after training win a little back. Not logging food never lowers it.")
                Text("The recovery times, sleep pressure and food amounts come from published studies. How many points each is worth is our own choice.")
                source("Heart recovery after exercise, 2013", "https://doi.org/10.1007/s40279-013-0083-4")
                source("How sleep pressure builds, 2025", "https://www.nature.com/articles/s44323-025-00039-z")
                source("Food and recovery, 2017", "https://doi.org/10.1186/s12970-017-0189-4")
                source("Rating how hard a workout felt, 2017", "https://doi.org/10.3389/fnins.2017.00612")
            }
            Section("Sleep Score (0–100)") {
                Text("Duration vs your goal, efficiency (asleep ÷ in bed), bed/wake-time consistency over 7 nights, and stage balance when your device records stages.")
            }
            Section("Strain & Training Load") {
                Text("Heart-rate-zone training impulse (TRIMP) from workouts and daytime heart rate, and the ratio of your 7-day to 28-day load to flag over- or under-training.")
            }
            Section("Energy (0–100)") {
                Text("Starts from overnight recovery, drains with activity and elevated heart rate while resting (stress), and recharges with rest and sleep.")
            }
            Section("Missing data") {
                Text("Short gaps (e.g. watch not worn one night) may be filled from your baseline. Filled values are marked Estimated with a confidence level, and are never used in challenges. When key inputs are missing we show \"Not enough data\" instead of guessing.")
            }
            Section {
                Text("Not medical advice.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("How Scores Work")
    }

    private func source(_ title: String, _ url: String) -> some View {
        Link(destination: URL(string: url)!) { Label(title, systemImage: "book").font(.subheadline) }
    }
}
