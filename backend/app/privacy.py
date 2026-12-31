"""Public pages Google Play links to: GET /privacy and GET /delete-account."""
from html import escape

from fastapi import APIRouter
from fastapi.responses import HTMLResponse

from app.core.config import settings

router = APIRouter()

_STYLE = """body{font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;max-width:680px;margin:40px auto;
padding:0 20px;line-height:1.6;color:#1b1b1f}h1{font-size:1.8rem}h2{font-size:1.15rem;margin-top:2rem}
.muted{color:#666}"""

_BODY = """
<h1>Dalafin privacy policy</h1>
<p class="muted">Last updated: 29 December 2026</p>
<p>Dalafin is a money-tracking app. This page explains what it stores and why.</p>

<h2>On your phone</h2>
<p>Your budget, wallets, spends, loans, rounds and shares are stored on your phone. You can use Dalafin without an account.</p>

<h2>If you create an account</h2>
<p>Dalafin stores, on its server in Microsoft Azure (South Africa North):</p>
<ul>
<li>your name and email address;</li>
<li>your password, stored only as a one-way hash;</li>
<li>a backup copy of your Dalafin data, so you can restore it on another phone.</li>
</ul>
<p>This is used only to sign you in and restore your data. It is not sold, shared, or used for advertising.</p>

<h2>Share prices and fees</h2>
<p>To show share prices, the Dalafin server reads the public ZSE and VFEX price sheet published by EFE Securities.
Your phone asks the Dalafin server for these prices; nothing about your holdings is sent. Fee rules come with the app
and from the Dalafin server.</p>

<h2>Notifications</h2>
<p>Reminders are scheduled on your phone. Dalafin does not send your data to a notification service.</p>

<h2>Deleting your data</h2>
<p>In the app, go to Profile, then Delete account. That deletes your account and its backup from the server.
Uninstalling the app deletes the data on your phone.</p>
"""


def _page(title: str, body: str) -> HTMLResponse:
    return HTMLResponse(f'<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">'
                        f'<meta name="viewport" content="width=device-width,initial-scale=1">'
                        f'<title>{title}</title><style>{_STYLE}</style></head><body>{body}</body></html>')


def _contact_email() -> str:
    return escape(settings.PRIVACY_CONTACT_EMAIL, quote=True) if settings.PRIVACY_CONTACT_EMAIL else ""


@router.get("/privacy", response_class=HTMLResponse, include_in_schema=False)
def privacy() -> HTMLResponse:
    e = _contact_email()
    contact = f'<h2>Contact</h2>\n<p><a href="mailto:{e}">{e}</a></p>\n' if e else ""
    return _page("Dalafin privacy policy", _BODY + contact)


@router.get("/delete-account", response_class=HTMLResponse, include_in_schema=False)
def delete_account_page() -> HTMLResponse:
    e = _contact_email()
    by_email = ""
    if e:
        by_email = (f'<h2>Without the app</h2>\n<p>Email <a href="mailto:{e}?subject=Delete%20my%20Dalafin%20account">{e}</a> '
                    f'from the email address you signed up with, asking to delete your account. '
                    f'It is deleted within 7 days and we reply to confirm.</p>\n')
    body = f"""
<h1>Delete your Dalafin account</h1>
<h2>In the app</h2>
<p>Open Dalafin, go to <b>Profile</b>, then tap <b>Delete account</b> and enter your password.
Your account is deleted straight away.</p>
{by_email}
<h2>What is deleted</h2>
<p>Your account (name, email and password hash) and the backup of your Dalafin data stored on the server.
Nothing is kept afterwards. Data on your phone stays until you uninstall the app.</p>
"""
    return _page("Delete your Dalafin account", body)
