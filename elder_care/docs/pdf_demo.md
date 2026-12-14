# Live PDF demo

The real-auth Records tab now opens the reference-based Health overview, with real owned records, patient/category/search filters, and Add New Health record. Upload/review is a separate screen. The existing mock prototype remains available when USE_REAL_AUTH is false. Dashboard readings are still sample data. No changes to the AI provider configuration are required.

## Backend prerequisite

The local backend at `D:\elder_care\eldercare_api` now includes authenticated `GET /api/v1/auth/patient-profiles`. It returns only the current user's owned care-group profiles, as `{id, full_name, relationship}`. There is no schema migration for this endpoint. Source copies for review are in `docs/backend-changes`; the actual backend files are `routes/patient_profiles.py`, `services/patient_profiles.py`, `tests/test_patient_profiles.py`, and the router registration in `main.py`.

Review/commit/push these backend files to your usual branch before pulling them on AWS. Do not add `.env` or unrelated `.env.example` changes.

The backend commit is now pushed on `feature/flutter-pdf-demo` (commit `27cdbe5`). For subsequent changes, use that branch. Local PowerShell commands below show the files belonging to this feature:

```powershell
cd D:\elder_care\eldercare_api
git diff -- main.py
git add main.py routes/patient_profiles.py services/patient_profiles.py tests/test_patient_profiles.py
git diff --cached --stat
git commit -m "Add owned patient profiles for lab report upload"
git push origin feature/flutter-pdf-demo
```

AWS terminal:

```bash
cd /srv/eldercare-backend
git status --short
# Continue only if the working tree is clean.
git fetch origin
git switch --track origin/feature/flutter-pdf-demo
git pull --ff-only
source .venv/bin/activate
python -m pip install -r requirements.txt
python -m alembic upgrade head
# Continue only if dependencies and migrations succeeded.
sudo systemctl restart eldercare-backend
```

After a few seconds, check service status and HTTPS health. In Postman, call `GET https://eldercare-api.duckdns.org/api/v1/auth/patient-profiles` with the current access token. The list must contain only profiles belonging to that account. If the route is not deployed, the app explains that profiles are unavailable; it does not substitute mock patients. An account without profiles gets an empty state.

If a backup of the latest catalog migration is needed, follow the existing AWS database backup procedure before applying it. The earlier catalog migration is still required for login/extraction; this new endpoint itself adds no migrations. Latest OpenAI provider/model configuration remains server-side.

## Run on the physical Android phone

```powershell
cd D:\elder_care\elder_care
flutter pub get
flutter run -d 10BE9L2TF9001KK --dart-define=USE_REAL_AUTH=true --dart-define=API_BASE_URL=https://eldercare-api.duckdns.org
```

Stop and relaunch the app because a native file-picker plugin was added. Hot reload does not register new plugins. Android uses the system document picker; no broad storage permission is requested. If the API has a temporary IP allowlist, the phone must reach it from an allowed public IP. Web access to AWS additionally needs an exact allowed frontend CORS origin on the backend; the current production backend does not provide that configuration.

## Demo steps

1. Log in with the AWS test account and open Records.
2. Select a real patient profile from the account; a single profile is preselected.
3. Choose a fictional PDF, JPG/JPEG or PNG of at most 10 MB, or use Scan with Camera on a supported device. The extension, PDF signature, and size are validated. Selection streams the file with a size cap before holding at most 10 MB in memory.
4. Tap Extract report. The file is sent only at this step. Requests include the current bearer token; an expired session refreshes once and reconstructs the multipart body. Network failures and provider failures do not silently resend the upload.
5. Review report metadata and expand each result. Numeric/text values and units are editable, including component values. Unknown report dates stay null. Reference ranges, flags, confidence, standardization and other untouched fields are preserved in the confirmation payload.
6. Check the review acknowledgement, then Confirm & save report. The same original PDF and edited report JSON are submitted. A successful response displays the server record ID and count saved.
7. Verify the saved lab report and private original file through backend administration. Saved reports now reload from the server, and tapping a report opens confirmed metadata/results. Original-file download, a full PDF viewer, record editing/deletion, and non-laboratory document categories remain outside this update. Images can be previewed before upload; PDFs show file information.

An uncertain save outcome disables resubmission and explains that the record may already have been saved. Check server/database status before starting a new upload of the same report. No idempotency endpoint exists yet, so the client cannot resolve that ambiguity automatically. Logging out clears the workflow through session routing. No documents, results, or patient choices are persisted by this client. Only the non-sensitive appearance preference is stored locally, using shared preferences.

## Validation

Flutter tests cover PDF validation, multipart data, complete report preservation, token refresh and retry boundaries, save ambiguity, the review/save screen, and a missing-profile API. Backend tests use a separate in-memory SQLite database to verify owner isolation, unauthenticated access, and empty profiles. These checks do not execute paid AI extraction or modify the live AWS database. Physical file-picker behaviour and the deployed end-to-end flow require the manual phone check above.


## Reference UI / image upload update

Profile now has Appearance > Device default / Light mode / Dark mode. Changes apply throughout the app and are remembered across restarts. Device default follows the operating-system appearance automatically. The camera uses the system camera; it takes a photo rather than performing automatic document-edge detection/cropping. Long report lists and result tables scroll naturally; user text scaling remains enabled.

Optional document title and hospital values carry into the editable review. Additional notes are sent in the confirmation multipart form and stored on the saved report. Save original document only saves the source with an empty results array and no invented date.

This update needs authenticated GET /api/v1/lab-reports (up to 100 owned reports per page, offset parameter), optional confirmation notes, and database migration 8b4c21a9d603. It must be deployed before relying on saved-record browsing/notes. No production database migration has been executed by Codex.

Review the backend changes on feature/flutter-pdf-demo, then commit/push only these files:

```powershell
cd D:\elder_care\eldercare_api
git status --short
git add main.py models/lab_report.py routes/ai_features.py services/ai_features.py routes/saved_reports.py services/saved_reports.py schemas/saved_reports.py alembic/versions/8b4c21a9d603_add_lab_report_notes.py tests/test_saved_reports.py tests/test_patient_profiles.py
git diff --cached --stat
git commit -m "Add saved report browsing and optional report notes"
git push origin feature/flutter-pdf-demo
```

Do not include `.env` or the pre-existing `.env.example` edit. After reviewing a clean AWS working tree and confirming the feature branch is checked out:

```bash
cd /srv/eldercare-backend
git status --short
git branch --show-current
git pull --ff-only origin feature/flutter-pdf-demo
source .venv/bin/activate
mkdir -p ~/eldercare-backups
umask 077
sudo -u postgres pg_dump -Fc eldercare_db > ~/eldercare-backups/before-report-notes-$(date +%Y%m%d-%H%M%S).dump
# Continue only if pull and backup succeeded.
sudo systemctl stop eldercare-backend
python -m alembic upgrade head
python -m alembic current
# Continue only if migration succeeded; expected head: 8b4c21a9d603.
sudo systemctl start eldercare-backend
```

After a few seconds, check service status and HTTPS health. Rebuild/relaunch Flutter to register the camera and preferences plugins. In Nginx's Elder Care `location /` block, use a body limit that allows a 10 MB document plus multipart metadata (for example `client_max_body_size 12m;`) and sufficient processing time (`proxy_read_timeout 150s;`). Validate with `sudo nginx -t` before reloading. Do not edit other projects' server blocks.


## Document preview and analysis flow

The live upload flow keeps the app's plum light/dark themes and shows Upload, Analysis, Review, and Complete steps. Images support pinch-to-zoom; PDFs render local bytes using pdfrx with page navigation and zoom. Preview is also available full screen. Review has Extracted Results and Original Document tabs; changing tabs does not discard edits or submit a new extraction. Result cards display the extracted value, unit and reference text, with the existing draft-based editor.

A scanning line runs over the selected document only while extraction is pending. It is a waiting animation, not measured backend progress. Reduced-motion settings disable the animation. There is no fabricated percentage, page-completion count, image-enhancement claim, background-job notification, or crop/rotate in this version. The existing API contract and backend deployment are unchanged; intermittent backend timeouts still require diagnosis.

Because pdfrx adds native dependencies, stop the existing Flutter run and start it again rather than relying on hot reload/restart. Run `flutter pub get` and then the physical-phone command above. Verify a real image and a multi-page PDF on the device. Widget tests cover native PDF rendering/page navigation on the test host, review-tab state retention, processing, retry and compact/reduced-motion layouts; these do not replace Android device testing.
