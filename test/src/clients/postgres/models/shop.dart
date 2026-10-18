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

import 'package:scribe/scribe.dart';
import 'package:scribe/src/capabilities/capability.dart';

import 'gen/capabilities/database.dart';

enum TeamRole { viewer, editor }

@database
DatabaseClient customers(DatabaseClientBuilder t) =>
    t..columns((c) => c..uuid('id', primary: true));

@database
DatabaseClient orders(DatabaseClientBuilder t) => t
  ..audited(keep: const Duration(days: 365))
  ..index(['ownerId', 'createdAt'], descending: ['createdAt'])
  ..index(
    ['ownerId', 'note'],
    unique: true,
    where: const IndexWhere.isNotNull('note'),
  )
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..uuid(
        'ownerId',
        owner: true,
        references: const Ref(customers, onDelete: OnChange.cascade),
      )
      ..text('status', index: true)
      ..integer('total', check: const Check.atLeast(0))
      ..text('note', nullable: true)
      ..jsonb('extra', nullable: true)
      ..text('apiToken', nullable: true, encrypted: true)
      ..timestamptz('createdAt', defaultsTo: Default.now),
  );

@database
DatabaseClient notes(DatabaseClientBuilder t) => t
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..text('body', unique: true)
      ..uuid(
        'orderId',
        nullable: true,
        references: const Ref(orders, onDelete: OnChange.cascade),
      )
      ..integer('version', version: true)
      ..timestamptz('changedAt', changedAt: true),
  );

@database
DatabaseClient orderLines(DatabaseClientBuilder t) => t
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..uuid(
        'ownerId',
        owner: true,
        references: const Ref(customers, onDelete: OnChange.cascade),
      )
      ..uuid(
        'orderId',
        references: const Ref(orders, onDelete: OnChange.cascade),
      )
      ..integer('quantity'),
  );

@database
DatabaseClient teams(DatabaseClientBuilder t) => t
  ..expires(const Duration(days: 30), from: 'deletedAt')
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..timestamptz('deletedAt', nullable: true, deletedAt: true),
  );

@database
DatabaseClient teamMembers(DatabaseClientBuilder t) => t
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..uuid(
        'customerId',
        owner: true,
        references: const Ref(customers, onDelete: OnChange.cascade),
      )
      ..uuid(
        'teamId',
        references: const Ref(teams, onDelete: OnChange.cascade),
      )
      ..text<TeamRole>('role', defaultsTo: TeamRole.editor)
      ..timestamptz('deletedAt', nullable: true, deletedAt: true),
  );

@database
DatabaseClient documents(DatabaseClientBuilder t) => t
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..uuid(
        'teamId',
        members: const Members(
          teamMembers,
          role: 'role',
          writers: {TeamRole.editor},
        ),
        references: const Ref(teams, onDelete: OnChange.cascade),
      )
      ..text('title')
      ..timestamptz('deletedAt', nullable: true, deletedAt: true),
  );

@database
DatabaseClient articles(DatabaseClientBuilder t) => t
  ..readableBy(Grantee.anyone, where: const PolicyWhere.isTrue('published'))
  ..writableBy(const Grantee.role('editor'))
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..uuid(
        'ownerId',
        owner: true,
        references: const Ref(customers, onDelete: OnChange.cascade),
      )
      ..text('title')
      ..boolean('published', defaultsTo: false)
      ..text(
        'note',
        nullable: true,
        readableBy: const Grantee.role('editor'),
      )
      ..text(
        'code',
        nullable: true,
        encrypted: true,
        searchable: true,
        unique: true,
      ),
  );

@database
DatabaseClient announcements(DatabaseClientBuilder t) => t
  ..readableBy(Grantee.signedIn)
  ..writableBy(const Grantee.role('admin'))
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..text('body'),
  );

@database
DatabaseClient favorites(DatabaseClientBuilder t) => t
  ..columns(
    (c) => c
      ..uuid(
        'customerId',
        primary: true,
        owner: true,
        references: const Ref(customers, onDelete: OnChange.cascade),
      )
      ..uuid(
        'articleId',
        primary: true,
        references: const Ref(articles, onDelete: OnChange.cascade),
      )
      ..text('label')
      ..integer('version', version: true),
  );

@database
DatabaseClient noteTags(DatabaseClientBuilder t) => t
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..text(
        'noteBody',
        references: const Ref(
          notes,
          column: 'body',
          onDelete: OnChange.cascade,
        ),
      )
      ..text('tag'),
  );

@database
DatabaseClient favoriteNotes(DatabaseClientBuilder t) => t
  ..foreignKey(
    ['customerId', 'articleId'],
    favorites,
    onDelete: OnChange.cascade,
  )
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..uuid(
        'customerId',
        owner: true,
        references: const Ref(customers, onDelete: OnChange.cascade),
      )
      ..uuid<ArticleId>('articleId')
      ..text('body'),
  );

@database
DatabaseClient bookings(DatabaseClientBuilder t) => t
  ..rule(const Rule.before('startsAt', 'endsAt'))
  ..rule(const Rule.oneOf(['cardId', 'transferId']))
  ..unique(['code', 'startsAt'])
  ..exclude('slot', sameAs: ['roomId'])
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..timestamptz('startsAt')
      ..timestamptz('endsAt')
      ..text('code', check: const Check.length(2, 8))
      ..text('codeKey', generated: const Generated.lower('code'))
      ..text(
        'cardId',
        nullable: true,
        check: const Check.matches(r'^card_[a-z0-9]+$'),
      )
      ..text('transferId', nullable: true)
      ..uuid<ArticleId>('roomId', nullable: true)
      ..timestamptzRange('slot', nullable: true),
  );

@database
DatabaseClient orderTotals(DatabaseClientBuilder t) => t
  ..view(
    'SELECT owner_id, count(*)::int AS orders FROM orders GROUP BY owner_id',
  )
  ..columns(
    (c) => c
      ..uuid<CustomerId>('ownerId', primary: true)
      ..integer('orders'),
  );

@database
DatabaseClient orderCounts(DatabaseClientBuilder t) => t
  ..materializedView(
    'SELECT owner_id, count(*)::int AS orders FROM orders GROUP BY owner_id',
  )
  ..columns(
    (c) => c
      ..uuid<CustomerId>('ownerId', primary: true)
      ..integer('orders'),
  );
