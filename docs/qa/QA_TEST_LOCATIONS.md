# Where to test the selected QA scope

Scope revision: 2026-11-20. Application baseline: `feat/landing-ui-refresh` /
`9b76539`. Only the user's selected areas **4-14** are included in the current
[test plan](QA_TEST_PLAN.md) and [CSV checklist](QA_TEST_CASES.csv).

Use **http://localhost:8081** for the Flutter application. Use
**http://localhost:4000** for the separate Phoenix administration and API.
Replace `JOB_ID`, `APPLICATION_ID`, `BOOKING_ID`, `DOCUMENT_ID`, `PROFILE_ID`,
`CERTIFICATE_ID` and other ID placeholders with actual QA-owned IDs. A template
containing an ID placeholder is not a working link until the value is replaced.

Sign in at <http://localhost:8081/#/login>. Candidate:
`candidate@demo.josjob.test`; employer: `employer@demo.josjob.test`. Both local
demo passwords are `JosJobDemo123!`. Use separate browser profiles. Obtain
dedicated coach, administrator, teacher and second-organization accounts for
role-dependent tests. Signing in to Flutter does not create the backend browser
session needed for Phoenix admin; open <http://localhost:4000/> and use the
environment's backend login/test-session setup separately.

## Location map

| User's area | Who | Where to open and what to select | Direct entry / test surface |
| --- | --- | --- | --- |
| 4. Navigation, reload, history, account switching | Candidate and employer in separate profiles | Dashboard -> Learn/Jobs switcher -> sidebar destination. On mobile use the drawer/bottom navigation. Use browser Reload, Back and Forward; sign out using Log out/Sign out, then sign in as the other account. | [Dashboard](http://localhost:8081/#/dashboard). State example: `http://localhost:8081/#/dashboard?view=jobs&tab=applications&scope=hiring&status=reviewing`. Reopen actual job/application/chat URLs copied from the address bar. |
| 5. Public job browsing/search/filter/sort/pages | Guest first, then a new candidate without organization membership | Open Jobs directly -> search field -> filters/advanced filters -> sort -> result pagination -> vacancy card. | [Public jobs](http://localhost:8081/#/jobs); detail template `http://localhost:8081/#/jobs/JOB_ID`. Dashboard alternative: Jobs -> Vacancies. |
| 6. Employer vacancy management | Employer with permission in the listing's organization | Jobs -> Vacancies -> Manage listings -> Post a job. For edits/deletion: open a listing -> Edit listing / Delete listing. Publication/expiry: Edit listing -> Listing status -> active/expired -> Save listing. | [Vacancies workspace](http://localhost:8081/#/dashboard?view=jobs&tab=vacancies). Manage listings is a control on the page, not a separate URL. Verify publication using a separate signed-out [public jobs](http://localhost:8081/#/jobs) window. |
| 7. CV editing, PDF selection, consent/application | Candidate; eligible owned PDF fixture | Jobs -> Curriculum Vitae -> Edit CV details / Choose saved PDF / Open PDF / Detach PDF. To apply: Jobs -> Vacancies -> open an active role -> Apply for this role -> review Profile to share -> consent checkbox -> Submit application. | [CV](http://localhost:8081/#/dashboard?view=jobs&tab=curriculum-vitae); [vacancies](http://localhost:8081/#/jobs); detail template `http://localhost:8081/#/jobs/JOB_ID`. A guest sees Sign in to apply instead. |
| 8. Hiring stages, rejection, withdrawal | Employer for stage changes/rejection; candidate for withdrawal | Employer: Jobs -> Applications -> Hiring -> open application -> stage action. Alternative: vacancy detail -> Review applicants -> application. Candidate: Jobs -> Applications -> My applications -> open application -> Withdraw. | [Hiring](http://localhost:8081/#/dashboard?view=jobs&tab=applications&scope=hiring); [My applications](http://localhost:8081/#/dashboard?view=jobs&tab=applications&scope=mine); detail template `http://localhost:8081/#/applications/APPLICATION_ID`. |
| 9. Hiring and coaching text chats | Both participants, in separate browser profiles | Hiring: application detail -> Open chat / View conversation. Coaching: Learn -> Live Coaching -> Your appointments -> Upcoming/History -> Open chat / View conversation. Use the message composer, Send and older-history controls. | Hiring template `http://localhost:8081/#/chats/application/APPLICATION_ID`; coaching template `http://localhost:8081/#/chats/coaching/BOOKING_ID`. Open via the application/appointment first to obtain its real ID. |
| 10. Coach approval, availability, bookings/conflicts | Coach, learner, administrator; second learner for slot conflicts | Coach: Coaching -> Coach workspace -> Your profile -> Save coach profile -> Your availability -> Add availability. Admin: Coaching -> Review coach profiles. Learner: Find a coach -> View profile & availability -> choose slot/book; manage under Your appointments -> Upcoming/History -> Cancel / Mark completed as permitted. | [Coaching](http://localhost:8081/#/coaching); dashboard alternative [Live Coaching](http://localhost:8081/#/dashboard?view=learn&tab=live-coaching). Teachers/admins can use the Coaching button in their own workspace. |
| 11. Courses, enrollment, bookmarks, certificates/documents | Learner/candidate; teacher for the upload UI | Learn -> Courses -> course card -> detail -> Sessions (classes) -> enroll in a free session. Check Learn -> My Courses. Use Save/View separately on course cards. Learn -> Certificates for certificate add/edit/delete. Open Documents directly -> Owned by me / Shared with me -> Share. Teacher workspace -> Upload document for PDF/DOC/DOCX uploads. | [Courses](http://localhost:8081/#/dashboard?view=learn&tab=courses); [My Courses](http://localhost:8081/#/dashboard?view=learn&tab=my-courses); [Certificates](http://localhost:8081/#/dashboard?view=learn&tab=certificates); [Documents](http://localhost:8081/#/documents); standalone [catalog](http://localhost:8081/#/explore). |
| 12. Administration, teacher invitations/permissions | Test superuser, authorized manager, teacher; ordinary user for denial checks | Teacher invitations: main app -> Teacher Invitations -> email/organization -> Send invitation / Resend. Admin CRUD: sign in to the separate backend and open the resource pages below. Teacher: main app login -> Teacher workspace. | [Teacher invitations](http://localhost:8081/#/admin/teacher-invitations). Phoenix resource pages are on **port 4000**, listed below. These are separate interfaces/sessions. |
| 13. Mobile layout/theme/keyboard/reduced motion | Candidate, employer and coach | Repeat the selected job/application/chat/coaching/course/certificate/document screens using responsive mode or real devices. Test Tab/Shift-Tab/Enter/Space/Escape, 200% zoom and OS/browser reduced motion. | Use the same feature URLs above at 320, 390, 768 and 1440px. Browser responsive mode/accessibility settings are the test tools. No separate landing/animation test suite is included. |
| 14. Privacy, unauthorized access, duplicates/concurrency | Two candidates, two employer organizations and coach/learner; API client | Open a QA record as its owner, copy its real ID/URL, and try it as an unrelated account. Submit application/stage/book-slot actions from two separate profiles. For crafted IDs, tokens, expected_status and client_id, use the API endpoints below. | UI routes above plus **http://localhost:4000/api** in Postman/Bruno/curl or browser developer tools. API JSON authorization is a Bearer access token; never put it in a screenshot or the test sheet. |

## Backend administration addresses

Open these with the backend browser session and the appropriate role. The
current router uses these paths directly; there is **no `/admin` prefix** on
these Phoenix pages.

| Page | URL | Main access requirement |
| --- | --- | --- |
| Users | <http://localhost:4000/users> | Platform administrator |
| Skills | <http://localhost:4000/skills> | Platform administrator |
| Industries | <http://localhost:4000/industries> | Platform administrator |
| Sections | <http://localhost:4000/sections> | Platform administrator |
| Roles | <http://localhost:4000/roles> | Platform administrator |
| Permissions | <http://localhost:4000/permissions> | Platform administrator |
| Organizations | <http://localhost:4000/organizations> | Authorized organization scope |
| Memberships | <http://localhost:4000/memberships> | Membership read/manage permissions |
| Membership roles | <http://localhost:4000/membership-roles> | Membership role permissions |
| Documents | <http://localhost:4000/documents> | Document management permissions |
| Courses | <http://localhost:4000/courses> | Course read/write permissions per operation |
| Classes | <http://localhost:4000/classes> | Class/enrollment permissions per operation |
| Enrollments | <http://localhost:4000/enrollments> | Enrollment permissions per operation |
| Teachers | <http://localhost:4000/teachers> | Teacher read/manage permissions; list/detail is read-only |

Role permissions and tenant scope must be tested on direct URL access as well as
menu visibility. Teacher invitation management is in Flutter on port 8081,
with its JSON API under `/api/admin/teacher-invitations` on port 4000.

## API test locations

These are request endpoints, not pages to paste into the frontend's address bar.
Use QA access tokens and records. Obtain tokens through the normal QA login/API
setup; public job reads are the exception that can omit authentication.

| Check | Method and path under http://localhost:4000 | Relevant cases |
| --- | --- | --- |
| Public jobs / details, filters, pagination | GET `/api/jobs`, GET `/api/jobs/JOB_ID` | JOB-01 to JOB-11, API-01/03/08 |
| Management scope and vacancy writes | GET `/api/jobs?scope=manage`, POST `/api/jobs`, PATCH/DELETE `/api/jobs/JOB_ID` | EMP-01 to EMP-10, API-02/05 |
| Candidate CV selection/ownership | GET/PATCH `/api/me/cv` | CV-01 to CV-06, API-02 |
| Submit once / duplicate / closure race | POST `/api/jobs/JOB_ID/applications` | APP-01 to APP-08, API-04/05 |
| Application scope/history/concurrent changes | GET `/api/applications?scope=hiring`, GET/PATCH `/api/applications/APPLICATION_ID` | HIRE-01 to HIRE-09, API-06/08 |
| Hiring chat history/send | GET/POST `/api/chats/application/APPLICATION_ID/messages` | CHAT cases with -H, API-07/08 |
| Coaching chat history/send | GET/POST `/api/chats/coaching/BOOKING_ID/messages` | CHAT cases with -C, API-07/08 |
| Live text-message delivery | WebSocket `ws://localhost:4000/socket/websocket`; authenticated topics `chat:application:APPLICATION_ID` and `chat:coaching:BOOKING_ID` | CHAT-06/09/10 and API-07; connect through the app's normal authenticated channel flow |
| Coaching directory/current appointments | GET `/api/me/live-coaching` | COACH-01/05/08/10/12 |
| Own coach profile / availability | PUT `/api/coaching/profile`, POST `/api/coaching/slots`, DELETE `/api/coaching/slots/SLOT_ID` | COACH-02/04 |
| Booking / cancellation / completion | POST `/api/coaching/bookings`, PATCH `/api/coaching/bookings/BOOKING_ID` | COACH-05 to COACH-09/12 |
| Coach review | GET `/api/coaching/admin/profiles`, PATCH `/api/coaching/admin/profiles/PROFILE_ID` | COACH-03, API-07 |
| Learning catalog / enrollment | GET `/api/catalog/courses`, GET `/api/catalog/courses/COURSE_ID`, POST/DELETE `/api/classes/CLASS_ID/enroll`, GET `/api/me/enrollments` | LEARN-01 to LEARN-05 |
| Summary scope | GET `/api/me/learning-overview?scope=learner` or `scope=organization`; GET `/api/me/jobs-overview` | LEARN-01/02, JOB-11 |
| Certificates | GET/POST `/api/me/certificates`, PATCH/DELETE `/api/me/certificates/CERTIFICATE_ID` | CERT-01 to CERT-06 |
| Document metadata / upload signing | GET/POST `/api/documents`, GET `/api/documents/DOCUMENT_ID`, POST `/api/documents/upload-url` followed by the signed storage PUT | DOC-01/02/04/05; eligible candidate-owned PDF setup |
| Document grants | GET/POST `/api/documents/DOCUMENT_ID/grants`, DELETE `/api/documents/DOCUMENT_ID/grants/GRANT_ID` | DOC-03 |
| Teacher invitation management | GET/POST `/api/admin/teacher-invitations`, POST `/api/admin/teacher-invitations/INVITATION_ID/resend` | ADMIN-01/02 |
| Invitation inspection/acceptance | GET `/api/invitations/TOKEN`, POST `/api/invitations/TOKEN/accept` | ADMIN-03; token is private test data |

## Practical starting points

- **Employer listing lifecycle:** start at Jobs -> Vacancies -> Manage listings.
  Publishing/expiring happens inside Edit listing through Listing status; there
  is no separate publication/expiry page.
- **Full hiring journey:** create a fresh QA role, apply as Candidate B, then use
  Employer A -> Jobs -> Applications -> Hiring -> that application. Stage notes
  are shared with the candidate. Use a separate application for rejection and
  another for withdrawal; terminal stages cannot be reset for reuse.
- **PDF prerequisite:** Curriculum Vitae selects an already owned eligible PDF;
  it does not upload one. Documents currently lists/shares documents. The file
  upload UI is Teacher workspace -> Upload document, without a supported direct
  frontend route for that upload screen. For a candidate-owned PDF, ask the QA
  environment owner for a fixture or upload via the authorized document API as
  that candidate; a teacher-owned shared file is not a candidate-owned resume.
- **Coaching chat:** create/approve a coach, add a future slot and book it as the
  learner. Your appointments -> Open chat works before the call window and does
  not need configured live video or course enrollment.
- **Conflict tests:** use two independent browser profiles/tokens and the same
  real QA record. Two tabs of the same browser profile normally share a session
  and cannot represent two different users.
- **Missing accounts/fixtures:** record the affected case as Blocked and identify
  what is missing. Do not test on real users or infer a pass from a hidden button.

The CSV has **Where to test (menu path)**, **Start URL / API endpoint**, and
**Method / tools** columns. Coaching/hiring chat entries have their own thread
type so the correct URL and pair of accounts are explicit for each run.
