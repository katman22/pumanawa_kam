# Kam's Tikanga(knowledge)

Various applications 

##### Prerequisites

The setup steps expect the following tools are installed on the system.

- Github
- Ruby [3.4.13](https://www.ruby-lang.org/en/news/2026/11/18/ruby-3-4-13-released/)
- Rails [8.0.2](https://rubyonrails.org/2025/3/12/Rails-Version-8-0-2-has-been-released)


## Shared web administration

`/admin/login` is the Whare Pūmanawa splash and ordinary HTML login. `/admin`
is the shared dashboard; existing resort/camera/filter/parking routes remain.
Web admins use `Admin::User` / `admin_users`; mobile `User`, identities, JWTs and
entitlements remain separate. HTTP Basic and ADMIN_USER/ADMIN_PASSWORD are no
longer used. Administrators have one product role: `super_admin` accesses both
products and user management; `canyon_admin` accesses Canyon resources only;
`mahi_tahi_admin` manages all Mahi Tahi organizations/content without Canyon or
platform user-management access; `organization_admin` needs explicit organization
membership; `mural_admin` retains legacy project-membership-scoped editing.
Direct URLs enforce these boundaries
with HTTP 403; dashboard/layout navigation follows the same predicates.
There is no public signup, password recovery or generic permissions framework.

Run the new migration, then create the first admin in the intended environment's
Rails console. Use only the pumanawa_kam database intended for that environment:
for production, run `RAILS_ENV=production bin/rails console` in the existing Render
application runtime after deployment migrations, then enter the following prompts.

```ruby
require "io/console"
print "Username: "
username = STDIN.gets.chomp
password = STDIN.getpass("Password (12+ characters): "); nil
confirmation = STDIN.getpass("Confirm password: "); nil
Admin::User.create!(username: username, password: password, password_confirmation: confirmation, role: :super_admin); nil
password = confirmation = nil
```

The prompt hides passwords and trailing nil prevents console echo. Never enter
real passwords as command literals, commit them or seed a default credential.
No production account is created automatically. Usernames are stripped/lowercased;
passwords require at least 12 characters and at most 72 bytes (bcrypt's limit).
Passwords are bcrypt hashes. Rails' encrypted cookie holds only admin_user_id,
with its ordinary CSRF protections and production HTTPS. Cookie key/domain are
unchanged; no cross-domain SSO or JWT-to-admin authentication is introduced.
Login resets the session; logout clears it. That also clears forecast recent
locations on the same browser/host. Deactivation rejects subsequent admin access:
`admin.update!(active: false)`. Password changes do not invalidate other browser
sessions; logout clears the current browser only. Login attempts are limited to
10 per IP per three minutes in process-local memory, not across workers/restarts.

The Phase C role migration promotes existing administrators to `super_admin` to
preserve their access. New accounts default to `mural_admin`, never super admin;
choose the intended role explicitly. PostgreSQL enforces the allowed role values.
Only super admins can manage `/admin/users` (username, role, active status and
manual password changes). Blank password fields on edit retain the current
password. There is no user deletion route. Model updates cannot demote/deactivate
the final active super admin; a transaction-scoped PostgreSQL advisory lock
serializes these rare changes, including changes to different admin rows.

Parking creation is now POST, and Create/Update services require the authenticated
admin as actor. Existing updated_by text records admin ID and username, bounded
to the field's existing 120-character limit. Basic
environment credentials are no longer an audit identity. No new cross-domain FK.

The splash chooses one supplied local photograph per render; no rotation or
network interaction is needed to sign in. It retains the mirrored/right-aligned
Whare Pūmanawa mark and responsive uncropped image treatment. Originals are
temporary curated assets; delivery optimization can be reviewed separately.


## Mahi Tahi administration and public pages

Mahi Tahi is the collaborative showcase product, by Whare Pūmanawa. Internal
`WharePumanawa` namespaces, asset names and existing URLs remain unchanged.

Browse the organization directory at `/whare_pumanawa` and the explicit mural
gallery at `/whare_pumanawa/murals`; individual mural permalinks use
`/whare_pumanawa/murals/:slug`. No new production hostname is configured. Mural
admins and super admins manage content at `/admin/whare_pumanawa/murals` inside
the existing shared Bootstrap shell. Canyon-only admins cannot access these routes.

`WharePumanawa::Mural` and `WharePumanawa::MuralPhoto` use their own prefixed tables
in the existing primary database/migration stream. Order is position then id.
Slugs persist after title edits; normalized-title duplicates get distinct slugs,
and the unique index plus bounded savepoint retry handles creation collisions.
The first published mural is selected initially; each published slug selects its
own detail panel. All published details, photos/attachments/blobs and selector
buttons are server-rendered for this small V1. Stimulus switches panels locally,
with pressed state, focus management and Left/Right/Home/End navigation. All
gallery images load eagerly so selecting a mural makes no additional request;
this deliberately increases initial image delivery for a small portfolio. Mobile
selectors scroll horizontally. Permalinks and no-JavaScript links remain usable.

Create a draft, upload one or more JPEG/PNG/WebP photographs, then edit each
photo's alt text and numeric position. Equal positions use id order; the first
photo supplies the hero/thumbnail. Upload batches are validated together and
persist together; the upload form's initial alt text can be refined per photo.
Slug values are read-only in administration. Publishing uses the ordinary mural
form and shows photo validation errors. Unpublish before removing the final valid
photo. Photo removal and mural deletion use DELETE with UI confirmation; mural
deletion removes owned photos. Active Storage purges attachment bytes through
its existing background job adapter. Parent-row locks serialize publishing,
photo mutations and deletion through these controllers.

Drafts may have incomplete photos. Publication requires at least one photo and
every photo must have an attached supported image plus nonblank descriptive alt
text. Public rendering also omits photos that later become invalid. Description
is treated as escaped plain text, with paragraphs preserved. Originals remain
stored; named variants are thumbnail (240x180 fill/crop) and hero (fit within
1600x1600, preserving aspect ratio and avoiding upscaling). Only JPEG, PNG and
WebP are accepted, up to 20 MiB. The first valid ordered photo supplies the hero.

Active Storage's standard three tables are installed once. Development uses
local Disk and test uses test Disk, as configured before Phase B. Install native
libvips for development/runtime; the local build is currently 8.18.7 and Rails
uses `config.active_storage.variant_processor = :vips`. Real fixture processing
and variant HTTP delivery are covered in tests; no image-processing stubs.

Production mural images explicitly select the `mural_artwork` S3-compatible
service through Rails' per-attachment service selector. This is separate from
the shared application's existing global storage setting. The selector defers
service construction until attachment use so absent future bucket credentials
do not break other application domains during eager loading. There is no Disk
fallback for production mural uploads. Supply these runtime settings before
uploading artwork in production; placeholders create no infrastructure:

- MURAL_STORAGE_BUCKET
- MURAL_STORAGE_REGION (default us-east-1)
- MURAL_STORAGE_ACCESS_KEY_ID
- MURAL_STORAGE_SECRET_ACCESS_KEY
- MURAL_STORAGE_ENDPOINT if using an S3-compatible provider instead of AWS S3

Keep originals in durable object storage, never the ephemeral Render web disk.
Back up originals and the database; derivatives can be regenerated. Do not copy
local/test blob records into production without moving their originals and
mapping service names. No bucket, credentials, Render service changes, direct
upload UI or dedicated worker was provisioned. Standard Rails analysis/purge jobs
use the existing job adapter; production durability of those jobs remains a
deployment consideration before enabling live uploads. Signed Active Storage
URLs are not private draft authorization; private delivery remains deferred.

Deferred: drag/drop ordering, public production hostname, private attachment
delivery, durable production object-storage provisioning, richer permissions,
signup/recovery and gallery search/filtering. See
research/whare_pumanawa_phase_c_implementation.txt for Phase C validation and
research/whare_pumanawa_phase_b_implementation.txt for the storage foundation.

## Contributor showcases

Mural administrators and super admins manage contributors at
`/admin/whare_pumanawa/contributors`. Contributors are content identities, not
login accounts. Edit name, plain-text bio, location, order and active status;
slugs are permanent and deletion is not exposed. Assign contributors using the
ordinary mural form select. Deactivating a contributor hides their showcase,
while existing published mural detail URLs remain available.

Public showcases use `/whare_pumanawa/contributors/:slug`. They select up to ten
distinct attached originals from that contributor's published murals, taking
ordered hero photos before supporting photos. CSS Grid supplies the exhibition
wall; mobile uses an editorial stack. Existing image dimensions determine
landscape/portrait/squareish slots, with a neutral fallback when unavailable.
No synchronous analysis, new variants, layout JavaScript or storage changes.
Images link to existing mural permalinks; bio/story excerpts stay bounded.

Migration `20261016000001` adds the contributor table and nullable mural FK,
then assigns existing unassigned murals to an initial `Whare Pūmanawa`
contributor. Edit this placeholder's name/content and reassign murals as needed.
It creates no contributor when there are no existing unassigned murals.
The initial backfill preserves mural slugs, publication state, timestamps and
all attachment/storage records. The FK remains nullable and model association
optional during this rollout so old application writers remain compatible.
The admin form requires a contributor, but legacy requests can still omit it.
Once old writers are retired and assignments reviewed, repeat the unassigned
audit/backfill before a separate NOT NULL migration; no automatic post-deploy
backfill or NOT NULL enforcement is bundled here. R2 configuration is unchanged.

See research/whare_pumanawa_contributor_showcase.txt for inspection, exact files,
validation results and remaining rollout considerations.

## Projects and collaborative editing

`Admin::User` is the authenticated identity, `Contributor` is public attribution,
and `WharePumanawa::Project` is the collaboration boundary above murals.
Start at `/admin/whare_pumanawa/projects`. Each assigned project has a public
showcase at `/whare_pumanawa/projects/:slug` when its organization is active.
The showcase reuses the existing exhibition wall and includes only that project's
published murals. Project active state does not introduce a publication rule;
unassigned legacy projects have no public showcase until organization assignment.

Super admins manage every project/mural without membership. Mural admins see
and manage only projects joined through `WharePumanawa::ProjectMembership` and
the murals in those projects. Canyon/inactive accounts receive no access, even
with stale membership rows. Membership removal takes effect on the next request.
Only super admins add/remove existing active mural admins. Future accounts gain
no blanket membership. A mural admin creating a project gets initial membership
in that new project within the same transaction, granting no access elsewhere.

Mural indexes and project selects use the same scoped capabilities as direct URL
authorization. Mural edits, publishing, deletion, photo upload, alt text/order and
photo removal enforce project access; mutations check again after parent locking.
Reassignment requires access to both the current and destination projects.
Admin mural saves require project assignment server-side using the additional
admin validation context alongside create/update, preserving slug callbacks.
Inactive projects remain editable by members; they do not unpublish their murals.
Project deletion has no route, and model/FK restrictions protect owned records.

Migration `20261016000002` adds projects/memberships and nullable mural project_id,
then backfills existing unassigned murals into **Whare Pūmanawa Collection** only
when needed. IDs, slugs, contributor assignments, published state, timestamps and
photos/attachments stay unchanged. Existing mural-admin accounts get a one-time
membership to that collection, including inactive accounts (which remain denied
while inactive). Super/canyon accounts receive no membership. This is deployment
bootstrap, not an ongoing synchronization task; do not rerun the initial grant
for future accounts.

The model/FK remain optional/nullable for older writers during rollout. Unassigned
murals are manageable only by super admins until assigned. Audit these rows after
deployment before a later reviewed NOT NULL migration. Contributor administration
remains product-wide public-attribution editing. Public contributor showcases
still compose published murals across projects, including inactive projects.
Existing gallery/detail URLs, R2/checksum settings and mobile/API auth are unchanged.
No private attachment delivery or generic Artwork domain is added.

The approved design is documented in
research/whare_pumanawa_project_collaboration.txt. Restoration provenance and
current validation are in research/whare_pumanawa_project_baseline_restoration.txt.

## Organizations above projects

Mahi Tahi is the product operated by Whare Pūmanawa. `WharePumanawa::Organization` represents
the supported artist, studio, collective or client; it is not an account.
An explicit `OrganizationContributor` join records public affiliations, including
contributors working with multiple organizations. It grants no login/edit access.
`Admin::User` remains the authenticated identity. `OrganizationMembership` grants
organization-wide administration to eligible `organization_admin` users, while
`ProjectMembership` retains narrower editing for `mural_admin` users.

Start at `/admin/whare_pumanawa/organizations`. Super and Mahi Tahi admins create/edit all
organizations, associate/remove existing contributors, and assign/reassign
projects. Mural admins can view only organizations inferred from their editable
projects; those organization pages list only their accessible projects. They
cannot edit organization identity, manage affiliations or move a project between
organizations, even when they can see both. New member-created projects must use
an inferred organization. A super admin must bootstrap their first context.
Existing project membership never grants access to sibling projects implicitly.

### Organization administrators and working dashboards

The additive organization-administration migration expands the string role
constraint and creates `whare_pumanawa_organization_memberships` with required
foreign keys and a unique organization/admin pair. It changes no existing account
roles, default role, project memberships, content, or attachments. Run migrations
before enabling the new roles. Older code does not understand the two new role
values: do not roll application code back after creating such accounts without
deliberately reassigning them. Migration rollback refuses to discard new roles
or organization memberships. No blanket membership backfill occurs.

A platform super admin creates an active user with role **Organization admin**
in Users, then a super admin or Mahi Tahi admin adds that user from the
organization's **Organization admins** section. Removal immediately revokes that
organization's access. Role alone grants no organization workspace. Product-wide
Mahi Tahi admins need no memberships and cannot manage platform users or Canyon.

All successful logins still land at `/admin`. Super, Canyon and product admins
retain their capability-based shared dashboard. Organization admins see a
single organization's workspace, a chooser containing only their assigned
organizations, or an explicit no-access state. They can edit their organization,
manage its projects/content/photos and contributor affiliations, but cannot
grant memberships or move a project to another organization. Public URLs and
the existing default/Canyon theme rules are unchanged.

Organization admins can create contributors associated with their organizations.
They may associate contributors already in their scope or active contributors
with published public work; unrelated private contributor records are not
offered. Shared public identities used outside their organizations require a
product/platform admin to edit, while removing an affiliation never deletes the
contributor. Legacy `mural_admin` global Contributor CRUD remains unchanged;
the future narrower participant identity/workflow is intentionally deferred.

Migration `20261017000001` adds organization/affiliation tables and a nullable
project organization FK. Only when NULL-owned projects exist, it creates the
editable **Existing Hosted Organization** migration placeholder and backfills
only NULL ownership. This is legacy data scaffolding, not Whare Pūmanawa's
platform identity. Rename/reassign it to the real organization after review.
No contributor affiliations or admin permissions are inferred by the migration.
Existing IDs, slugs, memberships, content, timestamps and attachments stay intact.
Admin project saves require organization; older writers retain nullable
compatibility. Final NOT NULL is deferred until a separate production audit.

Public `/whare_pumanawa` and `/whare_pumanawa/organizations` list active
organization identities without mixing artwork. Organization slug pages compose
only published murals owned through their projects, using the same bounded,
orientation-aware wall and existing image variants as contributor showcases.
Inactive Project state still does not unpublish work; no new Project publication
rule is introduced. Projects without published work are omitted from the public
project list. Associated active contributors link to their global portfolios,
which deliberately remain cross-organization at their existing URLs. Contributor
affiliation never widens organization content queries.

Inactive organizations disappear from the directory and their showcase returns
404; Project showcases under them also return 404. Existing published
mural/contributor URLs remain available. No organization deletion, private image authorization, new storage
configuration or infrastructure is added. R2 and AWS checksum compatibility
settings are unchanged. See research/whare_pumanawa_organization_foundation.txt
for exact files, validation and rollout considerations.
