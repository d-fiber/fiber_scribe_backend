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

/// What the process of a scribe server runs with: its environment
/// (`Environment.current.get<T>`), its structured journal (`Logger`), the
/// W3C trace of the request being served (`TraceContext`) and its metrics
/// (`Metrics`).
///
/// ```dart
/// import 'package:fiber_scribe_backend/process.dart';
///
/// final port = Environment.current.get<int>('PORT', fallback: 8080);
/// const log = Logger('payments');
/// final charged = Metrics.counter('app_charges_total', help: 'Charges.');
/// ```
library;

export 'src/process/config/environment.dart' show Environment;
export 'src/process/logging/logger.dart' show LogFormat, LogLevel, Logger;
export 'src/process/logging/trace_context.dart' show TraceContext;
export 'src/process/metrics/metrics.dart' show Counter, Gauge, Histogram, Metric, Metrics;
