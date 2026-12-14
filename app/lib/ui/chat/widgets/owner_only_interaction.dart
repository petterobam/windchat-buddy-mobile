// SPDX-FileCopyrightText: 2026 CikeSeven
// SPDX-License-Identifier: MIT
// See THIRD_PARTY_NOTICES.md.

/// Owner-only Host interactions never expose their payload to a share viewer.
///
/// The app currently ships Chinese and English. Keep this narrow fallback here
/// rather than adding a host-share flag to every generated localization file.
String ownerOnlyApprovalTitle(String localeName) =>
    localeName.startsWith('zh') ? '这条审批需要电脑确认' : 'Approval needed on the computer';

String ownerOnlyApprovalHint(String localeName) =>
    localeName.startsWith('zh') ? '请在电脑或主机所有者处处理这条审批。' : 'Handle this approval on the computer or with the host owner.';

String ownerOnlyQuestionTitle(String localeName) =>
    localeName.startsWith('zh') ? '这条提问需要电脑回答' : 'Question needs the computer';

String ownerOnlyQuestionHint(String localeName) =>
    localeName.startsWith('zh') ? '请在电脑或主机所有者处回答这个问题。' : 'Answer this question on the computer or with the host owner.';
