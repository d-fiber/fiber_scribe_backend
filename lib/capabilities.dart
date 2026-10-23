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
/// What a scribe server can do beyond answering a request, one capability
/// each: the tables of Postgres, the mail, the SMS, the queues, the crons,
/// the shared cache, the stored files, the realtime families and the
/// accounts.
///
/// A project declares what it uses in its `scribe.yaml`, which alchemy
/// edits: a table, an email, an SMS, a queue, a cron, a cache, a folder of
/// files, a realtime family or a role of the accounts, each with its
/// settings, the functions of `lib/` that hold code naming them. The
/// generator of `scribe_cli` writes, in the project's `lib/gen/`, one class
/// per capability with a static member per declaration, built from the
/// builder of its capability (`SmtpClientBuilder`, `SmsClientBuilder`,
/// `QueueClientBuilder`, `CronClientBuilder`, `CacheClientBuilder`,
/// `BucketClientBuilder`, `RealtimeClientBuilder`, `AuthClientBuilder`) and
/// typed as the client the builder extends (`SmtpClient`, `SmsClient`,
/// `QueueClient`, `CronClient`, `CacheClient`, `BucketClient`,
/// `RealtimeClient`, `AuthClient`); a table becomes a member of `Database`. A builder carries the settings and a client what the
/// code calls at run time, so a route that tried to change a setting would
/// not compile. The project reaches each declaration by the short name of
/// its capability. The classes of this library that end with `Capability`
/// hold what every declaration of a capability shares: its opening, its
/// closing, its fakes for tests, and the members a route calls, which the
/// generated classes forward.

/// An SMS sender or an object store written in a project tells a failure
/// that passes from one that will not by the exception it throws: a
/// `CloudUnavailable` when the provider cannot serve now, which the SMS queue
/// tries again, and a `CloudRefusal` when it refused the call itself, which
/// the SMS queue logs and drops.
///
/// ```yaml
/// # scribe.yaml
/// capabilities:
///   queue:
///     enabled: true
///     welcomeEmails: { model: WelcomeEmail, handle: sendWelcome }
///   auth: { enabled: true, roles: { user: {} } }
/// ```
///
/// ```dart
/// await Queue.welcomeEmails.push(WelcomeEmail(accountId: id));
/// await Auth.user.signIn.password(email: email, password: password, device: device);
/// ```
library;

export 'src/capabilities/messages/sms/address/phone_number.dart'
    show normalizePhone;
export 'src/capabilities/messages/sms/message/sms_message.dart' show SmsMessage;
export 'src/capabilities/messages/sms/sms_capability.dart' show SmsCapability;
export 'src/capabilities/messages/sms/sms_client.dart'
    show SmsClient, SmsClientBuilder;
export 'src/capabilities/messages/sms/transport/sms_sender.dart' show SmsSender;
export 'src/capabilities/messages/smtp/address/allowed_domains.dart'
    show AllowedDomains;
export 'src/capabilities/messages/smtp/address/mail_address.dart'
    show MailAddress;
export 'src/capabilities/messages/smtp/delivery/mail_event.dart' show MailEvent;
export 'src/capabilities/messages/smtp/drivers/smtp_mailer.dart'
    show SmtpMailer;
export 'src/capabilities/messages/smtp/message/email.dart' show Email;
export 'src/capabilities/messages/smtp/message/mail_attachment.dart'
    show BytesAttachment, MailAttachment;
export 'src/capabilities/messages/smtp/message/mail_language.g.dart'
    show MailLanguage;
export 'src/capabilities/messages/smtp/message/mail_tag.dart' show MailTag;
export 'src/capabilities/messages/smtp/smtp_capability.dart'
    show SmtpCapability;
export 'src/capabilities/messages/smtp/smtp_client.dart'
    show SmtpClient, SmtpClientBuilder;
export 'src/capabilities/messages/smtp/suppression/suppression_list.dart'
    show SuppressionList;
export 'src/capabilities/messages/smtp/transport/mail_url.dart'
    show MailUrl, SmtpCredentials, SmtpSecurity;
export 'src/capabilities/messages/smtp/transport/mailer.dart'
    show MailException, MailRefused, MailUnavailable, Mailer;
export 'src/capabilities/primitives/cron/cron_capability.dart'
    show CronCapability;
export 'src/capabilities/primitives/cron/cron_client.dart'
    show CronClient, CronClientBuilder;
export 'src/capabilities/primitives/cron/cron_event.dart'
    show CronEvent, CronSkip;
export 'src/capabilities/primitives/cron/run/cron_run.dart' show CronRun;
export 'src/capabilities/primitives/cron/run/cron_status.dart' show CronStatus;
export 'src/capabilities/primitives/cron/schedule/month_day.dart' show MonthDay;
export 'src/capabilities/primitives/cron/schedule/schedule.dart'
    show Calendar, Every, Schedule;
export 'src/capabilities/primitives/cron/schedule/time_of_day.dart'
    show TimeOfDay;
export 'src/capabilities/primitives/cron/schedule/time_zone.g.dart'
    show TimeZone;
export 'src/capabilities/primitives/cron/schedule/weekday.dart' show Weekday;
export 'src/capabilities/primitives/cron/scheduler/scheduler.dart'
    show Scheduler;
export 'src/capabilities/primitives/cron/state/cron_state.dart' show CronState;
export 'src/capabilities/primitives/queue/addressing/queue_url.dart'
    show PubSubQueueUrl, QueueUrl, SqsQueueUrl, ValkeyQueueUrl;
export 'src/capabilities/primitives/queue/brokers/broker.dart'
    show Broker, ReceivedMessage;
export 'src/capabilities/primitives/queue/brokers/pubsub_broker.dart'
    show PubSubBroker;
export 'src/capabilities/primitives/queue/brokers/sqs_broker.dart'
    show SqsBroker;
export 'src/capabilities/primitives/queue/dead/dead_letters.dart'
    show DeadJob, DeadLetters;
export 'src/capabilities/primitives/queue/declaration/job_retry.dart'
    show RetryWait;
export 'src/capabilities/primitives/queue/job/job_id.dart' show JobId;
export 'src/capabilities/primitives/queue/job/job_interruption.dart'
    show JobDiscarded, JobInterruption, JobSnoozed;
export 'src/capabilities/primitives/queue/job/queue_message.dart'
    show QueueMessage;
export 'src/capabilities/primitives/queue/queue_capability.dart'
    show QueueCapability;
export 'src/capabilities/primitives/queue/queue_client.dart'
    show QueueClient, QueueClientBuilder;
export 'src/capabilities/realtime/realtime_capability.dart'
    show RealtimeCapability;
export 'src/capabilities/realtime/realtime_client.dart'
    show RealtimeClient, RealtimeClientBuilder;
export 'src/capabilities/security/auth/account/account_event.dart'
    show AccountEvent;
export 'src/capabilities/security/auth/account/admission.dart'
    show Admission, Admitted, NotAdmitted;
export 'src/capabilities/security/auth/account/change/account_change.dart'
    show
        AccountChange,
        ChangeRefusal,
        ChangeRefused,
        Changed,
        CodeSent,
        PasskeyCreation,
        RecoveryCodesIssued,
        TotpStarted;
export 'src/capabilities/security/auth/account/change/account_changes.dart'
    show AccountChanges;
export 'src/capabilities/security/auth/auth_capability.dart'
    show AuthCapability;
export 'src/capabilities/security/auth/auth_client.dart'
    show AuthClient, AuthClientBuilder;
export 'src/capabilities/security/auth/auth_settings.dart' show AuthSettings;
export 'src/capabilities/security/auth/credential/mfa/role_mfa.dart'
    show RoleMfa;
export 'src/capabilities/security/auth/credential/passkey/role_passkeys.dart'
    show RolePasskeys;
export 'src/capabilities/security/auth/credential/password/password_hasher.dart'
    show PasswordHasher;
export 'src/capabilities/security/auth/credential/password/passwords.dart'
    show Passwords;
export 'src/capabilities/security/auth/credential/provider/apple/apple_signing.dart'
    show AppleSigning;
export 'src/capabilities/security/auth/credential/provider/open_id_settings.dart'
    show OpenIdSettings;
export 'src/capabilities/security/auth/crypto/key/es256_key.dart'
    show Es256PrivateKey;
export 'src/capabilities/security/auth/device/device_proof.dart'
    show DeviceProof;
export 'src/capabilities/security/auth/device/role_devices.dart'
    show RoleDevices;
export 'src/capabilities/security/auth/message/mail/auth_mail.dart'
    show AuthMail;
export 'src/capabilities/security/auth/message/mail/auth_notice.dart'
    show AuthNotice, AuthNoticeKind;
export 'src/capabilities/security/auth/message/sms/auth_sms.dart' show AuthSms;
export 'src/capabilities/security/auth/session/reauthentication.dart'
    show Reauthentication;
export 'src/capabilities/security/auth/session/role_sessions.dart'
    show RoleSessions;
export 'src/capabilities/security/auth/session/token/session_tokens.dart'
    show SessionTokens;
export 'src/capabilities/security/auth/sign_in/sign_in.dart' show SignIn;
export 'src/capabilities/security/auth/sign_in/sign_in_result.dart'
    show
        ChallengeRequired,
        MfaEnrollmentRequired,
        MfaRequired,
        NonceIssued,
        PasskeyChallenge,
        SignInRefusal,
        SignInRefused,
        SignInResult,
        SignedIn;
export 'src/capabilities/security/auth/sign_up/sign_up.dart' show SignUp;
export 'src/capabilities/security/auth/tables/gen/database.dart'
    show
        Account,
        AccountId,
        Device,
        DeviceId,
        Passkey,
        PasskeyId,
        Session,
        SessionId;
export 'src/capabilities/security/auth/token/token_purpose.dart'
    show TokenPurpose;
export 'src/capabilities/shared/realtime/presence.dart' show Presence;
export 'src/capabilities/shared/realtime/realtime_event.dart'
    show RealtimeEvent;
export 'src/capabilities/shared/realtime/topic.dart' show Topic;
export 'src/capabilities/storage/bucket/bucket_capability.dart'
    show BucketCapability;
export 'src/capabilities/storage/bucket/bucket_client.dart'
    show BucketClient, BucketClientBuilder;
export 'src/capabilities/storage/bucket/bucket_url.dart'
    show BucketUrl, GcsBucketUrl, S3BucketUrl;
export 'src/capabilities/storage/bucket/content/file_type.dart'
    show FileFamily, FileType;
export 'src/capabilities/storage/bucket/declaration/key_template.dart'
    show KeyTemplate;
export 'src/capabilities/storage/bucket/drivers/gcs_object_store.dart'
    show GcsObjectStore;
export 'src/capabilities/storage/bucket/drivers/s3_object_store.dart'
    show S3ObjectStore;
export 'src/capabilities/storage/bucket/index/stored_object.dart'
    show ObjectKey, StoredObject;
export 'src/capabilities/storage/bucket/object_store.dart'
    show ObjectStore, ResumableObjectStore;
export 'src/capabilities/storage/bucket/reconciliation.dart'
    show Reconciliation;
export 'src/capabilities/storage/bucket/upload_result.dart'
    show Stored, TooLarge, UploadRejected, UploadResult;
export 'src/capabilities/storage/bucket/visibility.dart' show Visibility;
export 'src/capabilities/storage/cache/cache_capability.dart'
    show CacheCapability;
export 'src/capabilities/storage/cache/cache_client.dart'
    show CacheClient, CacheClientBuilder;
export 'src/capabilities/storage/cache/cache_store.dart'
    show CacheStore, CacheWrite;
export 'src/capabilities/storage/cache/distributed_lock.dart'
    show DistributedLock;
export 'src/capabilities/storage/database/tables.dart';
export 'src/clients/cloud/http/cloud_exception.dart'
    show CloudException, CloudRefusal, CloudUnavailable;
