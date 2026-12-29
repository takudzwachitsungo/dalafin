"""The public privacy policy page that Google Play links to.

Run from backend/:  python -m unittest tests.test_privacy -v
"""
import os
import sys
import unittest

os.environ.setdefault("DATABASE_URL", "sqlite://")
os.environ.setdefault("SECRET_KEY", "test-secret")
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))

from fastapi.testclient import TestClient  # noqa: E402

from app.core.config import settings  # noqa: E402
from app.main import app  # noqa: E402


class PrivacyPageTest(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(app)
        self._contact = settings.PRIVACY_CONTACT_EMAIL

    def tearDown(self):
        settings.PRIVACY_CONTACT_EMAIL = self._contact

    def test_public_html_page_without_sign_in(self):
        r = self.client.get("/privacy")
        self.assertEqual(r.status_code, 200)
        self.assertIn("text/html", r.headers["content-type"])
        self.assertIn("<title>Dalafin privacy policy</title>", r.text)
        self.assertIn("Delete account", r.text)
        self.assertIn("South Africa North", r.text)
        self.assertNotIn("CONTACT_EMAIL", r.text)

    def test_contact_email_comes_from_settings_and_is_escaped(self):
        settings.PRIVACY_CONTACT_EMAIL = "help@example.com"
        r = self.client.get("/privacy")
        self.assertIn('<a href="mailto:help@example.com">help@example.com</a>', r.text)
        settings.PRIVACY_CONTACT_EMAIL = '<script>"x"@example.com'
        self.assertNotIn("<script>", self.client.get("/privacy").text)

    def test_no_contact_section_without_an_email(self):
        settings.PRIVACY_CONTACT_EMAIL = None
        self.assertNotIn("mailto:", self.client.get("/privacy").text)


class DeleteAccountPageTest(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(app)
        self._contact = settings.PRIVACY_CONTACT_EMAIL

    def tearDown(self):
        settings.PRIVACY_CONTACT_EMAIL = self._contact

    def test_public_page_explains_both_ways_to_delete(self):
        settings.PRIVACY_CONTACT_EMAIL = "help@example.com"
        r = self.client.get("/delete-account")
        self.assertEqual(r.status_code, 200)
        self.assertIn("text/html", r.headers["content-type"])
        self.assertIn("<title>Delete your Dalafin account</title>", r.text)
        self.assertIn("Profile", r.text)
        self.assertIn("Delete account", r.text)
        self.assertIn('href="mailto:help@example.com', r.text)
        self.assertIn("7 days", r.text)
        self.assertIn("backup", r.text)


if __name__ == "__main__":
    unittest.main()
