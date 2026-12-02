# JosJob QA handoff

Baseline: branch `feat/landing-ui-refresh`, commit `9b76539`.
Selected scope and test locations revised 2026-11-20.
This is a manual regression plan for the current implementation. The companion
[CSV test sheet](QA_TEST_CASES.csv) includes result, evidence and tester columns.
Every case starts as **Not run**; previous developer checks do not count as QA execution.
Scope is limited to the user-selected areas 4-14. Read
[where to test each area](QA_TEST_LOCATIONS.md) before starting. The CSV includes
a menu path, start URL and test method for every execution row. Eight shared-chat
scenarios are tracked separately for hiring and coaching.
There are 116 scenarios and 124 execution rows in this selected checklist.

## Selected scope

Included: navigation/account switching; public jobs; employer vacancies; CV and
applications; hiring stages; hiring/coaching text chat; coach profiles/approval,
availability and bookings; courses/enrollment/bookmarks/certificates/documents;
administration/invitations/permissions; UI/accessibility; privacy/concurrency.

Separate landing-page, registration/onboarding, Docker persistence, OAuth,
payments, live-video/VOD and RAG test suites are excluded. Login and pre-created
accounts are prerequisites. Use a free class for enrollment tests. Upload storage
and invitation delivery are prerequisites only for the selected document and
invitation cases, not a request for a wider provider integration suite.

## Environment and accounts

- Application: <http://localhost:8081>.
- Public jobs: <http://localhost:8081/#/jobs>.
- Landing page, including while signed in: <http://localhost:8081/#/welcome>.
- Backend/API and separate Phoenix administration: <http://localhost:4000>.
- Use separate browser profiles for employer, candidate and coach sessions.
- Prefix newly created test records `QA-<date>-<tester>-`; do not edit a real user's records.
- The public job list needs neither login nor organization membership. A new
  personal account can apply without an administrator provisioning permissions.
  Employer management and coach publication still require their own permissions.

| Account | Credentials / setup | Purpose |
| --- | --- | --- |
| Guest | Signed-out/private browser | Public landing, vacancies, login return |
| Candidate A | `candidate@demo.josjob.test` / `JosJobDemo123!` | Existing CV, staged applications and hiring chats |
| Employer A | `employer@demo.josjob.test` / `JosJobDemo123!` | Manage the fictional demo company's listings and applicants |
| Candidate B | Register a new personal QA account; no organization membership | Fresh onboarding, independent application and privacy checks |
| Employer B | Have an administrator provision a manager in a different QA organization | Cross-organization isolation |
| Coach + learner | Create two QA personal accounts; administrator approves the coach profile | Availability, bookings and coaching chat; no course enrollment required |
| Platform administrator | Obtain a dedicated test superuser from the environment owner | Coach review, teacher invitations and administration |
| Teacher + enrolled learner | Provision through the invitation/class flow | Teaching workspace, materials and class admission |
| Pending organization account | Register a disposable organization account | Pending-review routing |

Demo credentials are for the local fictional dataset only. There are no supplied
coach, teacher or administrator credentials: mark dependent cases **Blocked**
until those fixtures are provided, rather than reusing a real account.

The additive demo seed originally supplied 12 vacancies: 10 active, one draft and
one expired. Five applications start at Applied, Reviewing, Interview, Offer and
Hired respectively. These are persistent records: earlier tests may already have
changed their stages or counts. Confirm the current inventory before testing;
use fresh QA vacancies/applications for repeatable transitions. See
[the demo guide](../manual-job-testing.md) for vacancy names and optional seeding.
Do not reset the database or automatically rerun the seed between cases.

## Execution order and result rules

1. Run the smoke journey below in desktop Chrome.
2. Execute all P0 and P1 cases for the available roles.
3. Repeat the core journeys at mobile width, then run the P2 and API edge cases.
4. Complete the remaining browser/device matrix and record blocked fixtures.

**P0:** core journeys, privacy and access control. **P1:** normal functionality and
validation. **P2:** extended edge cases and compatibility. Priority does not make
an unexecuted case a pass.

Use **Not run**, **Pass**, **Fail**, **Blocked**, or **N/A** in the CSV. Record a
reason for Blocked/N/A. A missing test fixture or provider configuration is
Blocked for the dependent integration, while its unavailable-state UI can still
be tested. Unsupported planned features are outside acceptance, as listed below.

Recommended smoke journey:

1. Guest opens /#/jobs directly without logging in.
2. Guest searches, filters and opens an active vacancy.
3. Guest selects Apply, signs in, and returns to that exact vacancy's form.
4. Candidate reviews the profile, gives consent and submits once.
5. Employer finds that applicant in Hiring.
6. Candidate and employer exchange a message in separate sessions.
7. Employer advances Applied -> Reviewing -> Interview -> Offer -> Hired.
8. Candidate sees the same history and a read-only chat after Hired.
9. Candidate B sees public jobs and only their own applications/CV/certificates.
10. Resize, reload, and use Back/Forward without changing account or hiring scope.
11. With coaching fixtures, book a free session and exchange a coaching message.
12. Sign out and confirm private routes require authentication.

Browser targets: Chrome and Edge on desktop; Firefox; Safari/iOS where available;
Android Chrome. These are coverage targets, not a claim that all are certified.
Use 320px, 390px, 768px and 1440px viewports, portrait/landscape, keyboard-only
navigation, 200% zoom/text scaling and the OS reduced-motion setting. Record the
actual browser/version, viewport, build and role for each result.

## Test cases

API cases are explicitly marked **API** and can be performed with an API client
or browser developer tools. All other cases use the product UI. The location
guide separates Flutter on port 8081, Phoenix administration on port 4000 and
API requests under port 4000/api. Replace ID placeholders with QA-owned records.

### Navigation and account state

| ID | Priority | Role / prerequisites | Steps | Expected result |
| --- | --- | --- | --- | --- |
| NAV-01 | P0 | Candidate A | Switch Learn/Jobs and each available destination using desktop and mobile navigation. | Correct content and selected states appear; controls remain reachable. |
| NAV-02 | P0 | Employer A | Choose Hiring and a stage, resize desktop -> mobile -> desktop. | Hiring scope, selected stage and current content survive the shell change. |
| NAV-03 | P0 | Candidate A + Employer A | Reload direct job, application, chat and dashboard URLs. | The intended authorized page loads; dashboard view/tab and application scope/stage are restored from the URL. |
| NAV-04 | P1 | Signed-in account | Navigate across several screens, then use browser Back/Forward, including during the startup loading gate. | History matches the URL and visible page without losing navigation or showing the wrong scope. |
| NAV-05 | P0 | Candidate A -> Candidate B | Log out and switch accounts; inspect jobs, applications, CV, certificates, bookings and bookmarks. | Public jobs remain visible; private data and account-specific bookmarks do not leak between accounts. |
| NAV-06 | P0 | Guest | Open protected application/chat/dashboard routes directly. | Login or the appropriate guard appears; private data is not rendered before authentication. |
| NAV-07 | P1 | Guest + signed-in account | Open an unknown route, a malformed identifier and a deleted-record link. | A controlled fallback/not-found state appears with a usable way back; no crash. |
| NAV-08 | P1 | Signed-in account | Let the session expire during a read/save/send operation, then retry or sign in again. | Refresh/re-authentication is handled clearly; no action runs as another account or silently duplicates a write. |
| NAV-09 | P0 | Guest -> Candidate B | Open a vacancy directly, select Sign in to apply, reload login and sign in with an existing QA account. | The app returns to that same vacancy application form without automatically submitting or losing the selected job. |

### Public job discovery

| ID | Priority | Role / prerequisites | Steps | Expected result |
| --- | --- | --- | --- | --- |
| JOB-01 | P0 | Guest + Candidate B | Open active jobs without login, then as a new account with no organization membership. | Both can see public active listings across organizations. |
| JOB-02 | P0 | Guest | Open an active job detail directly and reload it. | Full published details load without a permission request; applying prompts for sign-in. |
| JOB-03 | P0 | Guest + unrelated candidate | Try direct links to known draft and expired listings. | Unauthorized viewers cannot see unpublished/inactive details; they are not exposed in the public list. |
| JOB-04 | P1 | Guest | Search by title, description and company, using mixed case and rapid typing. | Matching results are case-insensitive; the latest query wins over slower old responses. |
| JOB-05 | P1 | Guest | Test all employment types: full-time, part-time, internship, contract and freelance. | Every filter returns only matching records and has the correct selected state. |
| JOB-06 | P1 | Guest | Test remote, hybrid and onsite, location and industry; combine multiple filters. | Results satisfy the combined filters; clearing them restores ordinary browsing. |
| JOB-07 | P1 | Guest; disclosed salary fixtures | Select currency, minimum monthly salary and salary sorting. | Amounts are monthly whole currency units, with explicit currency; currencies are not converted or mixed in comparisons. |
| JOB-08 | P1 | Guest; undisclosed salary fixtures | Sort by newest and salary, including records with equal values and undisclosed salary. | Ordering is stable; undisclosed salaries are not shown as fabricated amounts. |
| JOB-09 | P1 | Guest; enough listings for multiple pages | Navigate forward/back through results, then change a filter. | Counts and pagination match results; the changed filter returns to a valid page without duplicates or omissions. |
| JOB-10 | P1 | Guest | Enter a no-match search; simulate a failed jobs request and retry. | Clear empty/error states appear; retry recovers without reloading the whole application. |
| JOB-11 | P1 | Candidate A | Compare Jobs overview active counts/latest vacancies to the public board. | Public listing scope is consistent while profile facts remain private; no fabricated AI match percentages appear. |

### Employer vacancy management

| ID | Priority | Role / prerequisites | Steps | Expected result |
| --- | --- | --- | --- | --- |
| EMP-01 | P0 | Employer A | Open Manage listings; create a QA draft with all required fields. | The saved draft belongs to the permitted organization, is editable by the employer and hidden from public browsing. |
| EMP-02 | P0 | Employer A + guest | Edit the draft, publish it, then open it as a guest. | Persisted details match; it becomes public only after activation, with a publication timestamp. |
| EMP-03 | P1 | Employer A | Edit description, location, industry, employment type, work mode, skills and responsibilities; reload. | Changes persist and appear consistently on cards/details. |
| EMP-04 | P1 | Employer A | Leave required fields blank; test negative/non-numeric salaries, maximum below minimum and an invalid currency. | Invalid values are rejected with field feedback; the form does not save incomplete or invalid data. |
| EMP-05 | P1 | Employer A | Save listings with both salary values omitted; test optional skills/responsibilities and field-length boundaries. | Valid optional omissions save; invalid lengths/values fail clearly rather than being silently corrupted. |
| EMP-06 | P0 | Employer A + guest | Expire a QA active listing and refresh both views. | It disappears from public discovery and can no longer accept a new application. |
| EMP-07 | P1 | Employer A | Filter Manage listings by draft, active and expired. | All permitted statuses appear in their correct management filter. |
| EMP-08 | P1 | Employer A | Cancel deletion of an unused QA listing, then confirm deletion. | Cancel preserves it; confirmation removes it; repeat/detail navigation handles its absence safely. |
| EMP-09 | P0 | Employer A; listing with application | Try deleting a listing with an application, then expire it instead. | Deletion is blocked; expiry preserves application history and existing records. |
| EMP-10 | P0 | Candidate B + Employer B; UI/API | Attempt to create/edit/delete Employer A listings without permission; try changing organization ownership in an update. | UI capabilities and server permissions agree; unauthorized writes and ownership reassignment fail. |

### Candidate CV and profile sharing

| ID | Priority | Role / prerequisites | Steps | Expected result |
| --- | --- | --- | --- | --- |
| CV-01 | P0 | Candidate A + Candidate B | Open Curriculum Vitae and compare to each account's saved details. | Identity/background belong to the signed-in account; missing facts remain empty rather than showing a sample persona. |
| CV-02 | P1 | Candidate B | Edit headline and summary, save/reload, then clear them. Test 200/201 headline and 4000/4001 summary characters. | Valid edits and clearing persist; over-limit values are rejected; onboarding background is preserved. |
| CV-03 | P0 | Candidate; owned standalone PDF fixture | Select an owned PDF, save, reopen the screen and open the PDF. | Only the explicitly selected eligible owned PDF becomes the resume; opening uses its stored URL. |
| CV-04 | P0 | Candidate; foreign/shared/course/non-PDF fixtures; API if needed | Attempt to select another user's, shared, course-linked or non-PDF document as the resume. | Ineligible documents cannot be used as the candidate's owned CV. |
| CV-05 | P1 | Candidate; selected PDF | Detach the PDF and reload; separately test an administrator deleting its underlying QA document. | Detaching preserves the file; deleted/ineligible references are cleared safely; no Open PDF action appears without a valid selection. |
| CV-06 | P1 | Candidate | Open certificates from the CV, review dates/background and retry a failed CV load. | Navigation works, dates retain their actual precision, and failure recovery does not overwrite saved facts. |

### Candidate application submission

| ID | Priority | Role / prerequisites | Steps | Expected result |
| --- | --- | --- | --- | --- |
| APP-01 | P0 | Candidate B; no organization membership | Apply to a fresh active QA vacancy after reviewing the form and giving consent. | Exactly one application is created at Applied, without organization provisioning. |
| APP-02 | P0 | Candidate | Try submitting without consent; inspect the employer/profile preview. | Consent is required; the candidate can see which saved profile and selected PDF will be shared. |
| APP-03 | P1 | Candidate | Submit valid optional cover letters, then test 4000/4001 characters. | Optional text is saved faithfully; over-limit submission is rejected. |
| APP-04 | P0 | Candidate; existing application | Double-click/submit again, reload, and reopen the same vacancy. | No duplicate application is created; the existing application is offered. |
| APP-05 | P0 | Candidate + Employer A | Submit, then edit the candidate CV/profile and inspect the existing application from both sides. | The submitted profile snapshot remains unchanged; unrelated/unselected documents are excluded. |
| APP-06 | P0 | Candidate + Employer A | Open the candidate's Applications and employer's Hiring views; filter by job/stage and test pagination. | Both locate the same record with correct scoped counts; each candidate sees only their own records. |
| APP-07 | P0 | Candidate | Withdraw an active QA application, first cancelling then confirming the dialog. | Cancel preserves the stage; confirm sets Withdrawn with history and read-only chat; it cannot reopen. |
| APP-08 | P0 | Candidate + Employer A; UI/API | Try applying to an expired/deleted listing or one's own managed vacancy; expire a listing while submission is pending. | Invalid/self applications are rejected; concurrent closure never creates a corrupt record or a server crash. |

### Employer hiring pipeline

| ID | Priority | Role / prerequisites | Steps | Expected result |
| --- | --- | --- | --- | --- |
| HIRE-01 | P0 | Employer A + candidate | Progress a fresh application through Applied -> Reviewing -> Interview -> Offer -> Hired; check both sessions after every step. | Each next stage saves once and appears consistently for employer and candidate. |
| HIRE-02 | P0 | Employer A; API if needed | Attempt to skip a stage, move backwards, reopen a terminal record or act as the candidate. | Invalid transitions are rejected; no extra history event is written. |
| HIRE-03 | P1 | Employer A + candidate | Add stage notes and inspect both accounts and history after reload. | Notes and ordered immutable stage history persist; notes are shared with the candidate, not private employer notes. |
| HIRE-04 | P1 | Employer A | Advance to Interview with no date, then use a separate record with a future local interview date/time. | Date is optional; a supplied future timestamp persists and displays with understandable local time/timezone. |
| HIRE-05 | P1 | Employer A; UI/API | Submit a past/malformed interview time and a note exceeding 2000 characters. | Invalid date/time or oversized notes are rejected with usable feedback. |
| HIRE-06 | P0 | Employer A | Reject separate active applications from Applied, Reviewing, Interview and Offer; test cancel/confirm. | Cancel makes no change; confirm records Rejected; terminal history remains accessible and cannot reopen. |
| HIRE-07 | P0 | Employer A in two browser profiles | Open the same application twice and submit conflicting stage changes. | One valid change wins; the stale action reports conflict/refresh instead of overwriting or duplicating history. |
| HIRE-08 | P0 | Candidate B + Employer B; UI/API | Open or update another candidate's application / another organization's hiring record by its URL or ID. | Unauthorized profiles, history, actions and chats remain inaccessible. |
| HIRE-09 | P1 | Employer A | Filter a populated hiring list, resize, reload and use Back/Forward. | Counts, selected stage and Hiring scope remain correct; mobile stage selection is usable. |

### Hiring and coaching chat

Run the common cases against **both** an active application and an eligible
coaching booking. The CSV expands common cases into `-H` (hiring) and `-C`
(coaching) rows so each thread type gets its own result and evidence.

| ID | Priority | Role / prerequisites | Steps | Expected result |
| --- | --- | --- | --- | --- |
| CHAT-01 | P0 | Two participants; both chat types | Open the conversation from the application/appointment on both sides and exchange messages. | Messages reach the correct private thread and persist after reload. |
| CHAT-02 | P0 | Two participants; both chat types | Compare blue/navy colors, Poppins, bubbles, timestamps, composer and empty/error states on desktop/mobile. | Hiring and coaching use the same chat theme and interaction patterns. |
| CHAT-03 | P1 | Two participants | Send multiline text, emoji, punctuation and a URL; try empty/whitespace-only text and 4000/4001 characters. | Valid text is preserved; blank and oversized messages are blocked; message content is not executed as markup/code. |
| CHAT-04 | P0 | Two participants | Simulate a failed send, keep the draft, reconnect and retry the same message. | Draft is retained after failure; retry produces one persisted message without duplicate bubbles. |
| CHAT-05 | P1 | Participants; more than 50 messages | Load older messages and repeat history loading. | Older history loads in chronological order without missing/duplicated messages; current messages remain reachable. |
| CHAT-06 | P1 | Two participants | Interrupt the WebSocket/network, reconnect, and send while live delivery is unavailable. | Fallback refresh/reconnection recovers messages; live and fetched messages merge without duplication. |
| CHAT-07 | P0 | Candidate + Employer A | Open conversations for Hired, Rejected and Withdrawn applications. | Existing messages are readable; sending is disabled and server-side sends are rejected. |
| CHAT-08 | P0 | Coach + learner | Inspect a cancelled booking, a suspended coach's booking and a completed booking. | Cancelled/suspended threads are read-only; completed coaching bookings retain messaging. |
| CHAT-09 | P0 | Unrelated account + administrator; UI/API | Try direct application/coaching chat URLs, message endpoints and channel subscriptions. | Only authorized participants/hiring managers gain access; platform administration alone does not grant coaching-chat access. |
| CHAT-10 | P1 | Authorized tester; API | Test repeated client IDs, the same ID with different content/context, more than 30 new messages/minute and access revocation while connected. | Identical retries are idempotent; conflicting reuse/rate excess is rejected; revoked access stops new reads, sends and deliveries. |

### Independent coaching

| ID | Priority | Role / prerequisites | Steps | Expected result |
| --- | --- | --- | --- | --- |
| COACH-01 | P1 | Signed-in learner; directory fixtures | Search coaches and open profiles/availability. | Only approved profiles and unbooked future availability appear; private email/other learners' bookings are not exposed. |
| COACH-02 | P1 | New coach | Save a profile, edit it and reload; try session durations below 15 or above 120 minutes. | Profile persists as pending until approved; valid duration is 15-120 minutes; invalid input is rejected. |
| COACH-03 | P0 | Platform administrator + coach | Approve, suspend and return a QA profile to pending; try self-approval as the coach. | Publication follows administrator status; the owner cannot grant approval or impersonate another profile owner. |
| COACH-04 | P1 | Approved coach | Add future availability, try past/overlapping slots, and remove an unbooked slot. | Valid future slots persist; invalid/conflicting slots fail; removing an unbooked slot hides it. |
| COACH-05 | P0 | Approved coach + learner with no course enrollment | Book a future slot, inspect both appointment lists and open chat before the call window. | One free one-on-one appointment is confirmed; no course enrollment or payment is required, and text chat works before the video admission window. |
| COACH-06 | P0 | Two learners + one slot | Attempt to book the same slot at almost the same time. | Only one confirmed booking exists; the other attempt reports unavailability/conflict. |
| COACH-07 | P0 | Coach/learner fixtures; API if needed | Try self-booking and overlapping learner bookings with different coaches. | Self-booking and overlapping confirmed appointments are rejected. |
| COACH-08 | P1 | Coach + learner | Cancel a future booking as either participant, including cancelling the confirmation dialog; try removing a booked slot. | Dialog cancel preserves the appointment; confirmed cancellation is reflected for both, releases the future slot and makes its chat read-only; booked slots cannot be silently removed. |
| COACH-09 | P1 | Coach + learner; ended appointment | Try completing before the end, as the learner, and as the coach after the end. | Only the coach can complete an eligible ended appointment; valid history remains visible. |
| COACH-10 | P1 | Coach + learner | Change browser timezone, refresh lists, and leave unsaved profile edits open during auto-refresh. | Appointment times display locally with timezone; lists refresh; unsaved profile text is not overwritten. |
| COACH-11 | P1 | Learner; no live-video credentials | Book and chat, then inspect Join call. | Booking/text chat work independently; joining is unavailable with a clear explanation until configured and within the appointment window. |
| COACH-12 | P0 | Coach + learner + unrelated account; API | Change booking IDs in read/cancel/complete requests and try an unrelated account. | Only the booked participants can read/cancel their own appointment, and only its coach can complete an eligible ended appointment. |

### Learning and course bookmarks

| ID | Priority | Role / prerequisites | Steps | Expected result |
| --- | --- | --- | --- | --- |
| LEARN-01 | P1 | Learner | Compare Learn overview to own enrollments, visible catalog and upcoming classes; test an empty account. | Counts/records match saved data; no invented study hours, ratings or progress appear in the real-data overview. |
| LEARN-02 | P1 | Authorized organization account + unrelated organization | Switch learner/organization scope and refresh. | Each summary uses the proper permitted organization; unauthorized scope fails clearly without exposing another team's data. |
| LEARN-03 | P1 | Learner | Browse/search/filter course catalog and open a course detail; repeat with no results. | Catalog visibility, cards, detail actions and empty states are consistent. |
| LEARN-04 | P0 | Learner; active free class | Enroll, inspect My Courses and overview, reload and attempt enrolling again. | Enrollment persists once and is shown for the correct learner/class. |
| LEARN-05 | P1 | Learner; enrollment | Open enrolled course/materials and test withdrawal where the UI exposes it. | Actions follow actual enrollment state; removal updates the user's lists and admission appropriately. |
| LEARN-06 | P1 | Candidate A + Candidate B | Save/remove a course bookmark, reload, and switch accounts in the same browser. | Bookmarks persist locally per account; saving does not affect another user. |
| LEARN-07 | P1 | Learner; second device/browser profile | Compare bookmarks across devices/profiles and read the save feedback. | UI describes device-local storage; cross-device synchronization is not claimed. |
| LEARN-08 | P1 | Learner | Resize course grids and open details with long course/category titles; simulate load failures and retry. | Cards/actions remain usable with no clipped/nested controls; error recovery and refresh work. |

### Certificates

| ID | Priority | Role / prerequisites | Steps | Expected result |
| --- | --- | --- | --- | --- |
| CERT-01 | P1 | Candidate B | Open an empty Certificates screen and add a valid self-reported certificate. | Empty guidance works; saved certificate appears after reload and is labeled self-reported. |
| CERT-02 | P1 | Candidate | Edit then delete a QA certificate, cancelling and confirming deletion. | Edits persist; cancel keeps it; confirmed deletion removes only the intended record. |
| CERT-03 | P1 | Candidate | Test missing title/issuer, length limits, future issue date, expiry before issue and a non-HTTP(S) credential link. | Invalid input is rejected with field feedback. |
| CERT-04 | P1 | Candidate | Add an expired certificate and one expiring today; open a valid credential link. | Expiry labels match dates; expiry today is not yet expired; valid links open correctly. |
| CERT-05 | P1 | Candidate; onboarding certification | Compare onboarding-derived and manually created records. | Onboarding certifications retain their source/recorded period and are read-only here; no issuer verification or automatic award is invented. |
| CERT-06 | P0 | Candidate B + administrator; API if needed | Read/update/delete another user's certificate by ID or forged owner fields. | Only caller-owned records are available, including for the caller's personal superuser view. |

### Documents and resume files

| ID | Priority | Role / prerequisites | Steps | Expected result |
| --- | --- | --- | --- | --- |
| DOC-01 | P1 | Candidate | Open Documents, reload, inspect empty results and simulate a failed load/retry. | Own/authorized document visibility is respected; empty/error/retry states are usable. |
| DOC-02 | P1 | Teacher; configured upload storage; authorized candidate API for resume setup | Teacher workspace -> Upload document: upload a test PDF and DOC/DOCX; simulate failed/interrupted upload. Use the authorized document API or a provided fixture when a candidate-owned PDF is needed. | Successful files create correct document metadata; failure is recoverable without a false success message; a teacher-owned shared document is not treated as a candidate-owned resume. |
| DOC-03 | P0 | Owner + recipient + unrelated account | Grant access to a QA document, open as the recipient, revoke access and retry. | Access follows the grant and visibility rules; unrelated/revoked recipients cannot read protected metadata/content beyond the storage model's documented limits. |
| DOC-04 | P1 | Candidate; eligible and ineligible PDFs | Return from document upload to CV selection and application preview. | Only an eligible explicitly selected owned PDF is shared as the resume; uploading alone does not auto-select it. |
| DOC-05 | P1 | Teacher + enrolled/non-enrolled learners | Upload/link QA course material and open it with each learner role. | Course material access follows ownership, course/class and grant rules; it is not automatically a learner-owned resume. |

### Administration and teacher roles

These cases cover the separate Phoenix administration surface as well as the
Flutter teacher/invitation screens. Do not assume an API JWT is a backend browser session.

| ID | Priority | Role / prerequisites | Steps | Expected result |
| --- | --- | --- | --- | --- |
| ADMIN-01 | P0 | Administrator + ordinary candidate | Open teacher invitations and administrative screens by menu and direct URL. | Authorized roles gain access; ordinary users cannot reach privileged data/actions. |
| ADMIN-02 | P1 | Administrator; configured mail delivery | Create and resend a QA teacher invitation; inspect the received invitation. | Correct recipient/organization/role is used; resend and delivery errors are visible and do not claim unverified delivery. |
| ADMIN-03 | P0 | Invitee; test valid, expired and consumed tokens | Accept the invitation, revisit it and try invalid tokens. | Valid acceptance creates/links the proper account/role once; invalid or reused tokens cannot grant access. |
| ADMIN-04 | P1 | Administrator + organization manager | Exercise authorized CRUD for users, organizations, skills/industries, roles/permissions, memberships, courses/classes and enrollments; repeat outside scope. | Validation and permission gates apply to every available operation; cross-organization records remain isolated. |
| ADMIN-05 | P1 | Teacher | Log in, inspect assigned classes/documents, open Coaching and sign out. | Teacher routing and assigned-class scope are correct; teacher status alone does not publish a coach profile. |

### UI consistency and accessibility

| ID | Priority | Role / prerequisites | Steps | Expected result |
| --- | --- | --- | --- | --- |
| UI-01 | P1 | All available roles | Compare dashboard, jobs, applications, chats, coaching, courses, certificates and Documents. | JosJob mascot/name, blue/navy palette, Poppins typography, buttons, fields, badges, dialogs and spacing are consistent; no old product branding. |
| UI-02 | P1 | All available roles | Repeat core actions at 320/390/768/1440px and after rotation/resizing. | No horizontal overflow, clipped action, inaccessible modal footer or lost active scope. |
| UI-03 | P1 | Keyboard-only tester | Tab/Shift-Tab through menus, filters, forms, previews, FAQ and dialogs; activate controls and dismiss dialogs where supported. | Focus is visible and ordered; actions work without a mouse; no focus trap or nested-button ambiguity. |
| UI-04 | P1 | Screen reader | Inspect field names/errors, selected filters, status badges, icon buttons and page headings. | Controls have useful names/states; meaning is not conveyed only through color; redundant labels do not overwhelm navigation. |
| UI-05 | P1 | All roles; 200% zoom/text scaling | Test long names, company names, titles, descriptions, currencies and translated/timezone-sensitive content. | Text wraps/truncates deliberately; important information/actions remain accessible. |
| UI-06 | P1 | All roles | Compare destructive and stage-change confirmation dialogs; cancel each once. | Actions identify the operation/next stage; cancelling makes no persistent change. |
| UI-07 | P1 | All roles; slow network | Observe loading, saving, sending, empty, denied and retry states across features. | Feedback is readable and consistent; repeated clicks do not duplicate writes; completed actions release loading controls. |
| UI-08 | P2 | Browser/device matrix | Repeat smoke flows in Chrome, Edge, Firefox, Safari/iOS and Android Chrome where available. | Core functionality and layout work; any browser-specific defect is recorded with version/device and reproduction steps. |
| UI-09 | P1 | Candidate/employer; OS/browser reduced motion | Enable reduced motion and repeat dashboard, vacancy, application, chat and coaching navigation; open dialogs and selected controls. | Nonessential motion is reduced without hiding content, breaking focus or disabling actions. |

### API, privacy and concurrency checks

| ID | Priority | Role / prerequisites | Steps | Expected result |
| --- | --- | --- | --- | --- |
| API-01 | P0 | API; no token, invalid token, refresh token | Read public active jobs without a token; then supply invalid/refresh credentials and call protected routes. | Anonymous active job reads work; invalid supplied credentials are rejected; private writes/reads still require a valid session. |
| API-02 | P0 | API; Candidate B + Employer B | Substitute IDs/user IDs/organization IDs in CV, application, chat, certificate, document and booking requests. | Server-side ownership and authorization apply regardless of hidden UI controls or forged fields. |
| API-03 | P1 | API | Send malformed IDs, page values, dates, unsupported filters and oversized text. | Controlled validation/not-found responses occur without stack traces or server crashes. |
| API-04 | P0 | API; isolated QA vacancy/candidate | Submit two applications concurrently for one candidate/listing. | Exactly one record is created; the other request reports a duplicate/conflict. |
| API-05 | P0 | API; isolated QA vacancy | Race application submission against listing deletion/expiry. | The system preserves referential integrity and valid listing/application state without a 500 error. |
| API-06 | P0 | API; two employer sessions | Send competing updates with the same expected application status. | One history transition is committed; the stale request cannot overwrite it. |
| API-07 | P0 | API/channels; disposable membership/profile | Revoke a hiring membership or suspend a coach while connected. | Subsequent REST access, sends and live deliveries are rechecked; unauthorized data is not delivered. |
| API-08 | P1 | API; enough synthetic QA records | Test application pages above 25 records, chat history above 50, and jobs page sizes/limits. | Pagination respects documented limits, authorized scope and stable ordering; counts reflect the authorized filtered collection. |

## Current boundaries and test blockers

- **Not implemented acceptance:** CV extraction/ranked job matching, skill-gap
  analysis/recommendations, generated CV PDFs, saved jobs, automatic certificate
  issuance/verification, password recovery and published preview legal documents.
- Quiz/assessment content is currently sample UI without its backend. Organization
  My Team, Training and Reports still use sample/demo sources. Their UI can be
  reviewed, but persistence/business correctness requires separate implementation.
- Chat currently has no attachments, read receipts, push notifications or global
  inbox. Stage notes are shared with the candidate. Hired/rejected/withdrawn
  hiring conversations are read-only. Completed coaching retains messaging.
- Coaching is free one-on-one; paid coaching and recurring availability are not
  part of this implementation. Text chat does not need live-video credentials.
- Local builds may lack Google OAuth, Stripe, upload storage, mail, video or RAG
  credentials. Obtain test configuration before marking their integration cases
  executable. Never use production billing for QA.
- Provider availability must be recorded separately from role authorization and
  successful unavailable-state handling. A booked session alone does not prove
  that video works.

Developer evidence at the baseline: release web build succeeded, all 13 Chromium
landing checks passed, and 111 native Flutter tests passed. One existing
registration test cannot compile browser-only Google JS interop on the native
runner. The latest backend `mix precommit` attempt was blocked by a WSL VM startup
timeout. Earlier backend successes are historical evidence, not a new result for
this QA run. Other browser/provider coverage remains to be executed.

## Bug report and sign-off

For every failure, include: case ID, tested commit, browser/device/viewport,
account role (no password/token), test data IDs, preconditions, numbered steps,
expected result, actual result, screenshot/video and sanitized console/network
evidence. Identify whether it reproduces after reload and in a fresh browser
profile. For concurrency bugs, record the two actions and their order/timestamps.

Report Critical/High/Medium/Low severity independently of case priority.
Treat data leaks, unauthorized hiring/chat access, corrupt/duplicate applications
and broken core apply/hire flows as release-blocking findings. Track every
blocked P0 case explicitly; do not mark it passed or silently omit it. QA sign-off
should name the exact build, passed/failed/blocked counts, outstanding bugs and
unexecuted integrations/devices, with an owner accepting any remaining exceptions.

Remove only QA-created records after evidence is collected. Never erase real
applications or messages, and do not delete the Docker database volume as cleanup.

Implementation references: [project map](../PROJECT_MAP.md),
[jobs](../api/jobs.md), [applications/chat](../api/applications-and-chat.md),
[coaching](../api/live-coaching.md), [CV](../api/curriculum-vitae.md),
[certificates](../api/certificates.md), [learning overview](../api/learning-overview.md),
[UI fixes](../ui-audit/2026-11-18/FIXES.md), and
[landing/animation verification](../ui-audit/2026-11-18/landing-daisyui.md).
