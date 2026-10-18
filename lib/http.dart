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

/// What a route of `routes/` receives and answers, and what composes routes
/// into a server: the request and the response, the context, the classes
/// of a route (`Get`, `Post`, ... `Subscription`) and their `Result`, the
/// router, the middleware, the authentication, the WebSockets, the static
/// files, the per-request scope and `serve`.
///
/// ```dart
/// import 'package:scribe/http.dart';
///
/// class Welcome extends Get<void> {
///   @override
///   Future<Result> call(RequestContext<void> context) async =>
///       const Ok('Welcome!');
/// }
/// ```
library;

export 'src/http/auth/authentication.dart'
    show
        Applies,
        basicAuthentication,
        bearerAuthentication,
        cookieAuthentication;
export 'src/http/auth/same_secret.dart' show sameSecret;
export 'src/http/endpoints/allowed_caller.dart' show AllowedCaller;
export 'src/http/endpoints/webhook/webhook_signature.dart'
    show WebhookSignature;
export 'src/http/messages/forms.dart' show FormData, UploadedFile;
export 'src/http/messages/method.dart' show HttpMethod;
export 'src/http/metrics/request_metrics.dart' show requestMetrics;
export 'src/http/middleware/cors.dart' show cors;
export 'src/http/middleware/provider.dart' show provider;
export 'src/http/middleware/request_deadline.dart'
    show defaultRequestDeadline, requestDeadline;
export 'src/http/middleware/request_scope_middleware.dart' show requestScope;
export 'src/http/middleware/security_headers.dart'
    show defaultContentSecurityPolicy, securityHeaders;
export 'src/http/rate_limit/rate_bucket.dart' show RateBucket;
export 'src/http/rate_limit/rate_decision.dart'
    show Allowed, Limited, RateDecision;
export 'src/http/rate_limit/rate_limit.dart' show RateLimit;
export 'src/http/rate_limit/rate_limiter.dart'
    show RateLimiter, RateLimiterPort, RateRefundPort;
export 'src/http/routing/pipeline.dart'
    show Handler, HandlerUse, Middleware, Pipeline;
export 'src/http/runtime.dart'
    show
        Cascade,
        Delete,
        Endpoint,
        Endpoints,
        Failure,
        Get,
        Head,
        Ok,
        Options,
        Pagination,
        PaginationContext,
        Patch,
        Post,
        Put,
        ReceiveContext,
        Request,
        RequestContext,
        Response,
        Result,
        RouteTable,
        Router,
        ScribeRoute,
        SendContext,
        Service,
        Subscription,
        Webhook,
        fromShelfHandler,
        fromShelfMiddleware,
        requestLogger,
        serve;
export 'src/http/server/live_reload.dart' show hotReload;
export 'src/http/server/scribe_server.dart'
    show DevelopmentMode, ProductionMode, ScribeServer, ServerMode;
export 'src/http/server/shutdown.dart' show closeOnSignal;
export 'src/http/server/static_files.dart' show createStaticFileHandler;
export 'src/http/web_socket/route_socket.dart' show RouteSocket;
export 'src/http/web_socket/upgrade.dart' show webSocketHandler;
