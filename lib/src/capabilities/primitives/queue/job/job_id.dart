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

/// The identifier of a job of type [T], answered by `QueueClient.push` and kept
/// across retries.
///
/// An identifier is text, and text from anywhere would fit where it is
/// expected: a job id of the reminders handed to the cancel of the emails,
/// an account id passed by mistake. Each of those compiles and does nothing,
/// which is the worst failure a cancel can have.
///
/// It is an extension type over the text, typed by the model of its queue,
/// with no public constructor and no relation to [String]: only the queue
/// makes one, `QueueClient.cancel` takes only those of its model, and a string
/// never passes. [value] gives the text, to store it or to key on it; it
/// costs nothing at run time.
///
/// A caller keeps what `push` answers, and hands it back to the same queue.
///
/// ```dart
/// final JobId<Reminder> id = await reminders.push(reminder);
/// await reminders.cancel(id);
/// await welcomeEmails.cancel(id); // does not compile
/// ```
extension type const JobId<T>._(String value) {
  /// The identifier written as [value], read back from a message or a
  /// row by the package.
  @internal
  const JobId.trusted(String value) : this._(value);
}
