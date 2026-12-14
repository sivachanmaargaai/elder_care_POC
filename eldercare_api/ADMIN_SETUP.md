# Lipid catalog setup

1. Apply the migration:

   ```bash
   alembic upgrade head
   ```

2. Promote the intended administrator account after that user has registered. Run this once in PostgreSQL, replacing the email:

   ```sql
   UPDATE users SET is_admin = TRUE WHERE email = 'admin@example.com';
   ```

3. The migration seeds the initial active lipid catalog entries. Catalog management is available only to users whose `users.is_admin` flag is true:

   - `POST /api/v1/lab-test-catalog/`
   - `GET /api/v1/lab-test-catalog/`
   - `GET /api/v1/lab-test-catalog/{catalog_id}`
   - `PATCH /api/v1/lab-test-catalog/{catalog_id}`

4. The extraction endpoint loads all active catalog entries from PostgreSQL and asks the model to match only clearly equivalent lipid tests. The backend checks every returned standard name against the active catalog. Unknown or uncertain tests remain `standard_test_name: null` and `standardization_status: "needs_review"`.

5. The confirmation endpoint rechecks the active catalog and saves the original `test_name`, approved `standard_test_name`, standardization status, and catalog UUID alongside the lab result.

There is intentionally no alias table, fuzzy matching, vector search, or automatic catalog creation in this POC. Deactivate catalog entries with `PATCH` and `is_active: false`; do not delete entries that may already be referenced by saved results.
