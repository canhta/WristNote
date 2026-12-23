import Testing

@testable import EngineKit

@Suite struct SpokenDueTests {
  @Test(arguments: [
    ("I'll call the dentist tomorrow morning", SpokenDate.daysAfterRecording(1)),
    ("Send it tonight", .daysAfterRecording(0)),
    ("I promised I'd pick up the cake on Saturday", .weekday(7, weeksAhead: 0)),
    ("Let's meet Friday next week", .weekday(6, weeksAhead: 1)),
    ("Finish it next Friday", .ambiguous),
    ("I will renew my passport before the end of March", .ambiguous),
    ("Someone should book the room next week", .ambiguous),
    ("Pay by March 31st, 2027", .date(year: 2027, month: 3, day: 31)),
    ("Pay on 5 January", .date(year: nil, month: 1, day: 5)),
    ("On Monday Minh asked me to send it by Thursday", .weekday(5, weeksAhead: 0)),
    ("Review the budget before Thursday's board meeting", .weekday(5, weeksAhead: 0)),
    ("Gửi bảng chấm công trước thứ Năm", .weekday(5, weeksAhead: 0)),
    ("Sáng mai mình gọi nhà cung cấp", .daysAfterRecording(1)),
    ("Chủ nhật tuần sau mình về quê", .weekday(1, weeksAhead: 1)),
    ("Nộp trước ngày 31 tháng 3", .date(year: nil, month: 3, day: 31)),
    ("Họp vào thứ hai", .weekday(2, weeksAhead: 0)),
    ("Tuần sau báo cáo kết quả", .ambiguous),
  ])
  func aDayIsReadAsItWasSaid(_ sentence: String, _ date: SpokenDate) {
    #expect(SpokenDue(in: sentence)?.date == date)
  }

  @Test(arguments: [
    "The second screen is too busy", "I may 5 times ask", "Màn hình thứ hai hơi rối",
    "Mình đang chờ chị Lan gửi hợp đồng", "", "Chapter 3, version 2",
  ])
  func aSentenceThatNamesNoDayHasNone(_ sentence: String) {
    #expect(SpokenDue(in: sentence) == nil)
  }

  @Test(
    arguments: [
      ("Send it by 3 pm on Friday", SpokenTime(hour: 15, minute: 0)),
      ("Call tomorrow at 9:30 a.m.", SpokenTime(hour: 9, minute: 30)),
      ("Lunch today at 12 pm", SpokenTime(hour: 12, minute: 0)),
      ("Họp lúc 3 giờ rưỡi chiều thứ Sáu", SpokenTime(hour: 15, minute: 30)),
      ("Ngày mai 9 giờ gọi cho Lan", SpokenTime(hour: 9, minute: 0)),
      ("Send it on Friday", nil),
    ] as [(String, SpokenTime?)])
  func aTimeOfDayComesWithItsDay(_ sentence: String, _ time: SpokenTime?) {
    #expect(SpokenDue(in: sentence)?.time == time)
  }
}
