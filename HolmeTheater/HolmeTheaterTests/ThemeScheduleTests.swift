// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import HolmeTheater

/// Which theme the calendar picks on a day. In UTC, so the results don't depend on where the tests run.
struct ThemeScheduleTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private let schedule = ThemeSchedule(windows: [:], calendar: calendar)
    private let everything = Set(AppTheme.allCases)

    private func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)))
    }

    @Test func newYearsRunsOverTheEndOfTheYear() throws {
        #expect(schedule.theme(on: try date(2026, 12, 31), among: everything) == .newYears)
        #expect(schedule.theme(on: try date(2027, 1, 1), among: everything) == .newYears)
    }

    @Test func winterRunsOverTheEndOfTheYearToo() throws {
        #expect(schedule.theme(on: try date(2027, 1, 2), among: everything) == .winter)
        #expect(schedule.theme(on: try date(2027, 3, 19), among: everything) == .winter)
        #expect(schedule.theme(on: try date(2027, 3, 20), among: everything) == .spring)
    }

    @Test func aHolidayBeatsTheSeason() throws {
        #expect(schedule.theme(on: try date(2026, 12, 26), among: everything) == .christmas)
    }

    @Test func withHolidaysLeftOutTheSeasonShows() throws {
        let seasons = Set(AppTheme.seasons)
        #expect(schedule.theme(on: try date(2026, 12, 25), among: seasons) == .winter)
    }

    @Test func christmasStartsTheDayAfterThanksgivingEnds() throws {
        // Thanksgiving 2026 is Thursday November 26; its theme runs to the day after.
        #expect(schedule.theme(on: try date(2026, 11, 26), among: everything) == .thanksgiving)
        #expect(schedule.theme(on: try date(2026, 11, 27), among: everything) == .thanksgiving)
        #expect(schedule.theme(on: try date(2026, 11, 28), among: everything) == .christmas)
    }

    @Test func halloweenTakesOverOctober() throws {
        #expect(schedule.theme(on: try date(2026, 9, 30), among: everything) == .fall)
        #expect(schedule.theme(on: try date(2026, 10, 1), among: everything) == .halloween)
        #expect(schedule.theme(on: try date(2026, 11, 1), among: everything) == .fall)
    }

    @Test func nothingShowsWhenNothingIsIncluded() throws {
        #expect(schedule.theme(on: try date(2026, 12, 25), among: []) == nil)
    }

    @Test func aMovedWindowIsUsed() throws {
        let custom = ThemeSchedule(
            windows: [.spring: .dates(start: MonthDay(month: 1, day: 10), end: MonthDay(month: 1, day: 20))],
            calendar: Self.calendar
        )
        #expect(custom.theme(on: try date(2027, 1, 15), among: [.spring]) == .spring)
        #expect(custom.theme(on: try date(2027, 3, 25), among: [.spring]) == nil)
    }

    @Test func theTwentyNinthOfFebruaryIsTheTwentyEighthInOtherYears() throws {
        let leapDay = MonthDay(month: 2, day: 29)
        #expect(leapDay.date(in: 2027, calendar: Self.calendar) == Self.calendar.date(from: DateComponents(year: 2027, month: 2, day: 28)))
        #expect(leapDay.date(in: 2028, calendar: Self.calendar) == Self.calendar.date(from: DateComponents(year: 2028, month: 2, day: 29)))
    }

    @Test func upcomingDatesForWinterInJanuaryStartedLastYear() throws {
        let dates = try #require(schedule.upcomingDates(for: .winter, from: try date(2027, 1, 15)))
        #expect(Self.calendar.component(.year, from: dates.start) == 2026)
        #expect(Self.calendar.component(.year, from: dates.end) == 2027)
    }
}

/// The settings around the schedule, kept in defaults of their own.
@MainActor
struct ThemeSettingsTests {
    private func settings() -> ThemeSettings {
        let name = "ThemeSettingsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return ThemeSettings(defaults: defaults)
    }

    @Test func turnedOffNoThemeApplies() {
        let settings = settings()
        settings.isEnabled = false
        #expect(settings.appliedTheme == nil)
    }

    @Test func aChosenThemeAppliesWhenTheCalendarIsntPicking() {
        let settings = settings()
        settings.isAutomatic = false
        settings.manualTheme = .halloween
        #expect(settings.appliedTheme == .halloween)
    }

    @Test func aPreviewShowsOverTheAppliedTheme() {
        let settings = settings()
        settings.previewTheme = .easter
        #expect(settings.activeTheme == .easter)
        settings.previewTheme = nil
        #expect(settings.activeTheme == settings.appliedTheme)
    }

    @Test func settingTheDefaultWindowIsntACustomOne() {
        let settings = settings()
        settings.setWindow(AppTheme.spring.defaultWindow, for: .spring)
        #expect(!settings.hasCustomWindow(.spring))
        settings.setWindow(.dates(start: MonthDay(month: 1, day: 1), end: MonthDay(month: 1, day: 2)), for: .spring)
        #expect(settings.hasCustomWindow(.spring))
        settings.reset()
        #expect(settings.isDefault)
    }
}
