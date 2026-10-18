// Copyright (C) 2026 Fiber
//
// All rights reserved. This script, including its code and logic, is the
// exclusive property of Fiber. Redistribution, reproduction,
// or modification of any part of this script is strictly prohibited
// without prior written permission from Fiber.
//
// Conditions of use:
// - The code may not be copied, duplicated, or used, in whole or in part,
//   for any purpose without explicit authorization.
// - Redistribution of this code, with or without modification, is not
//   permitted unless expressly agreed upon by Fiber.
// - The name "Fiber" and any associated branding, logos, or
//   trademarks may not be used to endorse or promote derived products
//   or services without prior written approval.
//
// Disclaimer:
// THIS SCRIPT AND ITS CODE ARE PROVIDED "AS IS" WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE, OR NON-INFRINGEMENT. IN NO EVENT SHALL
// Fiber BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
// EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING BUT NOT LIMITED TO LOSS OF USE,
// DATA, PROFITS, OR BUSINESS INTERRUPTION) ARISING OUT OF OR RELATED TO THE USE
// OR INABILITY TO USE THIS SCRIPT, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//
// Unauthorized copying or reproduction of this script, in whole or in part,
// is a violation of applicable intellectual property laws and will result
// in legal action.

import 'package:meta/meta.dart';

/// A category of emails, such as `onboarding` or `security`, that a
/// template sends under: a value of an enum the project declares.
///
/// Amazon SES counts deliveries, bounces and complaints per tag, read from
/// the `X-SES-MESSAGE-TAGS` header of the message, which other servers
/// ignore, so a tag tells whether the security emails land while the
/// onboarding ones bounce. As the value of an enum of the project, a tag
/// cannot be misspelled, and the editor lists the tags as one types.
///
/// It is an interface only an enum can implement, since it implements
/// `Enum`: an enum declared `implements MailTag` is a set of tags with no
/// other line, and nothing but the value of an enum can be a tag. The name
/// of the value is what the header and the callbacks carry.
///
/// ```dart
/// enum AppTag implements MailTag { onboarding, security, billing }
///
/// @smtp
/// SmtpClient<Account> welcome(SmtpClientBuilder<Account> m) => m
///   ..subject((account) => 'Welcome')
///   ..text((account) => 'Your account is ready.')
///   ..tag(AppTag.onboarding);
/// ```
abstract interface class MailTag implements Enum {}

/// A tag name SES takes: 1 to 256 letters, digits, underscores or dashes,
/// which the name of any enum value is, unless it holds a `$`.
final RegExp _name = RegExp(r'^[A-Za-z0-9_-]{1,256}$');

/// Checks that the name of [tag] is one SES takes, and throws an
/// [ArgumentError] otherwise.
@internal
void checkTag(MailTag tag) {
  if (!_name.hasMatch(tag.name)) {
    throw ArgumentError.value(
      tag.name,
      'tag',
      'must be 1 to 256 letters, digits, underscores or dashes',
    );
  }
}
