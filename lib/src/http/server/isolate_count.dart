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

/// How many isolates a production server serves on: `ISOLATES`, or one per
/// processor the process may use.
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:scribe/src/process/config/environment.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The most isolates a server serves on, 64.
///
/// Each isolate opens its own pools to Valkey and Postgres, so a mistyped
/// `ISOLATES` of a thousand would open thousands of connections before the
/// first request.
const maxIsolates = 64;

/// The number of isolates a production server serves on, `ISOLATES` when
/// it is set, otherwise [availableProcessors], at most [maxIsolates].
///
/// An isolate runs on one core at a time, so a server of one isolate
/// leaves every other core idle; with one isolate per core, the process
/// serves on all of them. `ISOLATES=1` serves on one.
///
/// Throws a [ConfigurationError] when `ISOLATES` is not a whole number from
/// 1 to [maxIsolates].
///
/// ```dart
/// serverIsolates(Environment({'ISOLATES': '4'})); // 4
/// serverIsolates(Environment({})); // the processors, such as 8
/// ```
@internal
int serverIsolates(Environment environment) {
  final set = environment.get<int?>('ISOLATES');
  if (set == null) return math.min(availableProcessors(), maxIsolates);
  if (set < 1 || set > maxIsolates) {
    throw ConfigurationError.invalid(
      'ISOLATES',
      'a whole number from 1 to $maxIsolates',
    );
  }
  return set;
}

/// The number of processors this process may use: those of the machine,
/// fewer when a cgroup quota caps the process.
///
/// `Platform.numberOfProcessors` counts the cores of the machine, also in
/// a container that `docker run --cpus 2` or a Kubernetes limit holds to
/// two of them; an isolate per core of the host would then fight for two
/// cores and open pools for nothing. The quota is read from [cpuMaxPath],
/// the `cpu.max` of cgroup v2, which Docker and Kubernetes write; a file
/// that is missing or unreadable, as outside Linux, leaves the count of the
/// machine.
///
/// ```dart
/// availableProcessors(); // 2 in a container held to two of eight cores
/// ```
@internal
int availableProcessors({String cpuMaxPath = '/sys/fs/cgroup/cpu.max'}) {
  final processors = Platform.numberOfProcessors;
  final String text;
  try {
    text = File(cpuMaxPath).readAsStringSync();
  } on FileSystemException {
    return processors;
  }
  final quota = cpuQuota(text);
  return quota == null ? processors : math.min(processors, quota);
}

/// The whole processors a cgroup v2 `cpu.max` of [text] lets the process
/// use, rounded up, or null when it sets no quota or does not read.
///
/// The file holds the quota and the period in microseconds, or `max` for
/// no quota: `150000 100000` is one processor and a half, so two.
///
/// ```dart
/// cpuQuota('200000 100000\n'); // 2
/// cpuQuota('150000 100000'); // 2
/// cpuQuota('max 100000'); // null
/// ```
@internal
int? cpuQuota(String text) {
  final parts = text.trim().split(' ');
  if (parts.length != 2) return null;
  final quota = int.tryParse(parts[0]);
  final period = int.tryParse(parts[1]);
  if (quota == null || period == null || quota <= 0 || period <= 0) {
    return null;
  }
  return (quota + period - 1) ~/ period;
}
