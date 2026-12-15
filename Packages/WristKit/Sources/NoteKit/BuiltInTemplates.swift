import Foundation

extension Template {
  /// The built-in Templates in `language`, Default first. They are code, not
  /// stored data: an app update changes them for every later Note, and the
  /// Notes already written keep their snapshot.
  public static func builtIns(in language: TemplateLanguage) -> [Template] {
    BuiltIn.all.map { $0.template(in: language) }
  }

  /// Default in `language`: no instructions and no sections, so the Note is
  /// written the way it always has been.
  public static func `default`(in language: TemplateLanguage) -> Template {
    BuiltIn.standard.template(in: language)
  }

  /// The built-in Template with `id` in `language`; nil for any other ID.
  public static func builtIn(_ id: TemplateID, in language: TemplateLanguage) -> Template? {
    BuiltIn.all.first { $0.id == id }?.template(in: language)
  }
}

/// One built-in Template, written natively in each language.
private struct BuiltIn {
  struct Text {
    let name: String
    let summary: String
    let instructions: String
    let sections: [TemplateSection]
  }

  let id: TemplateID
  let english: Text
  let vietnamese: Text

  func template(in language: TemplateLanguage) -> Template {
    let text = language == .vietnamese ? vietnamese : english
    return Template(
      id: id, name: text.name, summary: text.summary, instructions: text.instructions,
      sections: text.sections)
  }

  static let standard = BuiltIn(
    id: .default,
    english: Text(
      name: "Default",
      summary: "The usual Note: a title, a one-liner and your Items.",
      instructions: "", sections: []),
    vietnamese: Text(
      name: "Mặc định",
      summary: "Ghi chú như thường lệ: tiêu đề, một câu tóm tắt và các mục của bạn.",
      instructions: "", sections: [])
  )

  static let all: [BuiltIn] = [
    standard,
    BuiltIn(
      id: .oneOnOne,
      english: Text(
        name: "1:1",
        summary: "A one-on-one: updates, concerns, feedback and next steps.",
        instructions:
          "This is a one-on-one between me and one other person. Keep it short and personal. Focus on how things are going, anything either of us is worried about, and feedback given in either direction.",
        sections: [
          TemplateSection(heading: "Updates", focus: "What each of us reported since last time."),
          TemplateSection(
            heading: "Concerns", focus: "Worries, blockers or tension that came up."),
          TemplateSection(heading: "Feedback", focus: "Feedback given or asked for, either way."),
          TemplateSection(heading: "Next steps", focus: "What happens before the next 1:1."),
        ]),
      vietnamese: Text(
        name: "1:1",
        summary: "Buổi gặp riêng: cập nhật, băn khoăn, góp ý và việc tiếp theo.",
        instructions:
          "Đây là buổi gặp riêng giữa tôi và một người khác. Viết ngắn gọn, gần gũi. Chú ý tình hình công việc, những điều hai bên còn lo lắng và các góp ý qua lại.",
        sections: [
          TemplateSection(heading: "Cập nhật", focus: "Mỗi người đã báo gì từ lần gặp trước."),
          TemplateSection(
            heading: "Băn khoăn", focus: "Điều đang lo, đang vướng hoặc còn căng thẳng."),
          TemplateSection(heading: "Góp ý", focus: "Góp ý đã nói hoặc được nhờ, từ cả hai phía."),
          TemplateSection(heading: "Việc tiếp theo", focus: "Những gì cần xong trước buổi sau."),
        ])
    ),
    BuiltIn(
      id: .standUp,
      english: Text(
        name: "Stand-up",
        summary: "A short team check-in: done, next and blocked.",
        instructions:
          "This is a short team stand-up. Be brief: one line per person where names were said. Put blockers first if anyone is stuck.",
        sections: [
          TemplateSection(heading: "Done", focus: "What people finished since the last stand-up."),
          TemplateSection(heading: "Next", focus: "What people plan to do today."),
          TemplateSection(heading: "Blockers", focus: "What is stopping anyone, and who can help."),
        ]),
      vietnamese: Text(
        name: "Họp nhanh",
        summary: "Cập nhật nhanh của nhóm: đã xong, sắp làm và đang vướng.",
        instructions:
          "Đây là buổi họp nhanh của nhóm. Viết thật gọn: mỗi người một dòng nếu có nêu tên. Nếu có ai đang bị vướng thì nêu trước.",
        sections: [
          TemplateSection(
            heading: "Đã xong", focus: "Những việc mọi người đã làm xong từ hôm qua."),
          TemplateSection(heading: "Sắp làm", focus: "Những việc mọi người định làm hôm nay."),
          TemplateSection(heading: "Đang vướng", focus: "Điều gì đang cản trở và ai có thể giúp."),
        ])
    ),
    BuiltIn(
      id: .customerCall,
      english: Text(
        name: "Customer call",
        summary: "A call with a customer: needs, objections and what was promised.",
        instructions:
          "This is a call with a customer or client. Focus on what they need and why, the problems they described in their own words, objections or doubts, and anything promised to them. Keep numbers, dates and product names exactly as said.",
        sections: [
          TemplateSection(heading: "Customer needs", focus: "What they want and why it matters."),
          TemplateSection(
            heading: "Pain points", focus: "Problems they described, as they put them."),
          TemplateSection(heading: "Objections", focus: "Doubts, concerns or pushback."),
          TemplateSection(heading: "Next steps", focus: "What each side will do next."),
        ]),
      vietnamese: Text(
        name: "Gọi khách hàng",
        summary: "Cuộc gọi với khách: nhu cầu, vướng mắc và những gì đã hứa.",
        instructions:
          "Đây là cuộc gọi với khách hàng hoặc đối tác. Chú ý khách cần gì và vì sao, những khó khăn khách kể theo cách của họ, các băn khoăn hay phản đối, và mọi điều đã hứa với khách. Giữ nguyên số liệu, ngày tháng và tên sản phẩm như đã nói.",
        sections: [
          TemplateSection(heading: "Nhu cầu", focus: "Khách muốn gì và vì sao điều đó quan trọng."),
          TemplateSection(heading: "Khó khăn", focus: "Những vấn đề khách kể, theo lời của họ."),
          TemplateSection(heading: "Băn khoăn", focus: "Những nghi ngại, lo lắng hoặc phản đối."),
          TemplateSection(heading: "Bước tiếp theo", focus: "Mỗi bên sẽ làm gì tiếp."),
        ])
    ),
    BuiltIn(
      id: .interview,
      english: Text(
        name: "Interview",
        summary: "An interview: background, answers, strengths and doubts.",
        instructions:
          "This is an interview, and I am usually the interviewer. Focus on what the candidate said about their experience and how they answered the main questions. Report what was said, not a verdict: never decide whether to hire.",
        sections: [
          TemplateSection(
            heading: "Background", focus: "Experience and roles the candidate described."),
          TemplateSection(
            heading: "Key answers", focus: "The main questions and how they were answered."),
          TemplateSection(heading: "Strengths", focus: "What stood out well, in what was said."),
          TemplateSection(heading: "Doubts", focus: "Gaps or answers that need checking."),
        ]),
      vietnamese: Text(
        name: "Phỏng vấn",
        summary: "Buổi phỏng vấn: kinh nghiệm, câu trả lời, điểm mạnh và điểm cần xem lại.",
        instructions:
          "Đây là buổi phỏng vấn, thường tôi là người phỏng vấn. Chú ý những gì ứng viên kể về kinh nghiệm và cách họ trả lời các câu hỏi chính. Chỉ ghi lại điều đã nói, không kết luận có nên tuyển hay không.",
        sections: [
          TemplateSection(heading: "Kinh nghiệm", focus: "Kinh nghiệm và vị trí ứng viên đã kể."),
          TemplateSection(
            heading: "Câu trả lời chính", focus: "Các câu hỏi chính và cách ứng viên trả lời."),
          TemplateSection(heading: "Điểm mạnh", focus: "Điều nổi bật trong những gì đã nói."),
          TemplateSection(
            heading: "Cần xem lại", focus: "Chỗ còn thiếu hoặc câu trả lời cần kiểm tra."),
        ])
    ),
    BuiltIn(
      id: .lecture,
      english: Text(
        name: "Lecture / Class",
        summary: "A class or talk: main ideas, examples and what to review.",
        instructions:
          "This is a lecture or class. Write it as study notes: the main ideas in the order they were taught, the examples used to explain them, and anything the speaker said would be tested or is important.",
        sections: [
          TemplateSection(
            heading: "Main ideas", focus: "The ideas taught, in the order they came."),
          TemplateSection(heading: "Examples", focus: "Examples and cases used to explain them."),
          TemplateSection(
            heading: "To review", focus: "What the speaker stressed, assigned or said to remember."),
        ]),
      vietnamese: Text(
        name: "Bài giảng / Lớp học",
        summary: "Buổi học hoặc bài nói: ý chính, ví dụ và những gì cần ôn.",
        instructions:
          "Đây là một bài giảng hoặc buổi học. Viết như vở ghi để ôn bài: các ý chính theo thứ tự đã giảng, các ví dụ dùng để giải thích, và những gì người giảng nhấn mạnh là quan trọng hoặc sẽ kiểm tra.",
        sections: [
          TemplateSection(heading: "Ý chính", focus: "Các ý đã giảng, theo thứ tự."),
          TemplateSection(heading: "Ví dụ", focus: "Ví dụ và tình huống dùng để giải thích."),
          TemplateSection(
            heading: "Cần ôn", focus: "Điều được nhấn mạnh, bài được giao hoặc cần ghi nhớ."),
        ])
    ),
    BuiltIn(
      id: .brainstorm,
      english: Text(
        name: "Brainstorm / Project review",
        summary: "Ideas and options, what was chosen, and the risks.",
        instructions:
          "This is a brainstorm or project review. List the ideas and options raised, even the ones that were set aside, then what the group settled on and the risks or open questions left.",
        sections: [
          TemplateSection(heading: "Ideas", focus: "Every idea or option raised, briefly."),
          TemplateSection(heading: "Chosen direction", focus: "What was agreed, and why."),
          TemplateSection(heading: "Risks", focus: "Risks, doubts and open questions left."),
        ]),
      vietnamese: Text(
        name: "Động não / Rà soát dự án",
        summary: "Ý tưởng và phương án, hướng đã chọn, cùng các rủi ro.",
        instructions:
          "Đây là buổi động não hoặc rà soát dự án. Liệt kê các ý tưởng và phương án đã nêu, kể cả những cái bị gác lại, rồi đến hướng cả nhóm đã chọn và các rủi ro hay câu hỏi còn bỏ ngỏ.",
        sections: [
          TemplateSection(
            heading: "Ý tưởng", focus: "Mọi ý tưởng hoặc phương án đã nêu, viết ngắn."),
          TemplateSection(heading: "Hướng đã chọn", focus: "Điều đã thống nhất và lý do."),
          TemplateSection(heading: "Rủi ro", focus: "Rủi ro, băn khoăn và câu hỏi còn bỏ ngỏ."),
        ])
    ),
  ]
}
