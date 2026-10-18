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

/// The request, the response, and what takes one to the other.
///
/// A request and a response hold what they carry in representations of
/// scribe's own, private, so a project writes its routes against scribe
/// alone, whatever server writes the messages: shelf_io serves them by
/// default, the engine of `scribe/core/` with `SCRIBE_ENGINE=1`, and only
/// the boundary with each (`server/serve.dart`, `server/shelf_bridge.dart`,
/// `server/engine_bridge.dart`, `server/engine_serve.dart`) touches it. The parts share those private
/// fields, which is why they form a single library: a router rewrites the
/// path of a request, a cascade reads the status of a response, and
/// neither is something a route should do.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:engine/engine.dart' as engine;
import 'package:http_parser/http_parser.dart';
import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/realtime/realtime_capability.dart';
import 'package:scribe/src/capabilities/shared/realtime/presence.dart';
import 'package:scribe/src/capabilities/shared/realtime/realtime_bus.dart';
import 'package:scribe/src/capabilities/shared/realtime/realtime_event.dart';
import 'package:scribe/src/capabilities/shared/realtime/topic.dart';
import 'package:scribe/src/clients/valkey/valkey.dart';
import 'package:scribe/src/clients/valkey/valkey_exception.dart';
import 'package:scribe/src/http/auth/same_secret.dart';
import 'package:scribe/src/http/endpoints/allowed_caller.dart';
import 'package:scribe/src/http/endpoints/webhook/webhook_signature.dart';
import 'package:scribe/src/http/messages/forms.dart';
import 'package:scribe/src/http/messages/method.dart';
import 'package:scribe/src/http/middleware/request_deadline.dart';
import 'package:scribe/src/http/rate_limit/rate_bucket.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/http/rate_limit/rate_limit.dart';
import 'package:scribe/src/http/rate_limit/rate_limiter.dart';
import 'package:scribe/src/http/rate_limit/unproven_quota.dart';
import 'package:scribe/src/http/routing/pipeline.dart';
import 'package:scribe/src/http/web_socket/capped_socket.dart';
import 'package:scribe/src/http/web_socket/upgrade.dart';
import 'package:scribe/src/process/config/environment.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/process/logging/redaction.dart';
import 'package:scribe/src/types/errors/refusal.dart';
import 'package:scribe/src/types/models/json_model.dart';
import 'package:scribe/src/types/pagination/cursor_page.dart';
import 'package:scribe/src/types/scope/caller.dart';
import 'package:scribe/src/types/scope/request_scope.dart';
import 'package:scribe/src/types/scope/system.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf_io.dart' as shelf_io;

part 'context/context.dart';
part 'context/context_state.dart';
part 'context/decoded_context.dart';
part 'endpoints/admission.dart';
part 'endpoints/body_decoding.dart';
part 'endpoints/endpoint.dart';
part 'endpoints/endpoints.dart';
part 'endpoints/idempotency.dart';
part 'endpoints/methods.dart';
part 'endpoints/pagination.dart';
part 'endpoints/service.dart';
part 'endpoints/subscription/realtime_session.dart';
part 'endpoints/subscription/subscription.dart';
part 'endpoints/webhook/delivery_ledger.dart';
part 'endpoints/webhook/webhook.dart';
part 'messages/body.dart';
part 'messages/headers.dart';
part 'messages/message.dart';
part 'messages/request.dart';
part 'messages/request_source.dart';
part 'messages/response.dart';
part 'messages/result.dart';
part 'middleware/access_log.dart';
part 'routing/cascade.dart';
part 'routing/matched_route.dart';
part 'routing/path_pattern.dart';
part 'routing/route.dart';
part 'routing/route_pattern.dart';
part 'routing/route_table.dart';
part 'routing/router.dart';
part 'server/engine_bridge.dart';
part 'server/engine_serve.dart';
part 'server/serve.dart';
part 'server/shelf_bridge.dart';

/// The key of the shelf context under which the route parameters are put
/// when a request crosses into shelf code.
///
/// It is the key `package:shelf_router` uses, so a shelf middleware that
/// reads route parameters finds them when it runs inside a scribe router.
const _routeParamsKey = 'shelf_router/params';

/// The key of the shelf response context that marks [Router.routeNotFound]
/// and every copy of it while the response goes through shelf code, so an
/// enclosing router still tries its next route once it comes back.
const _routeNotFoundKey = 'scribe/routeNotFound';

/// The parameters of a request no router matched, shared so reading them
/// allocates nothing.
final _emptyParams = UnmodifiableMapView(<String, String>{});
