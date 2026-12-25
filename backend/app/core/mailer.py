"""Sends password-reset codes by email.

Set SMTP_HOST (and SMTP_PORT, SMTP_USER, SMTP_PASSWORD, SMTP_FROM) to send real mail.
Without SMTP_HOST, outside production, the code is written to the server log so a
developer can test the flow; in production without SMTP nothing is sent.
"""
import logging
import smtplib
from email.message import EmailMessage
from app.core.config import settings

log = logging.getLogger("dalafin.mailer")


def send_reset_code(email: str, code: str) -> None:
    if not settings.SMTP_HOST:
        if settings.ENVIRONMENT != "production":
            log.warning("Password reset code for %s: %s (SMTP_HOST not set; not emailed)", email, code)
        else:
            log.error("Password reset requested but SMTP_HOST is not set; no email sent")
        return
    msg = EmailMessage()
    msg["Subject"] = "Your Dalafin reset code"
    msg["From"] = settings.SMTP_FROM or settings.SMTP_USER or "no-reply@dalafin.app"
    msg["To"] = email
    msg.set_content(
        f"Your Dalafin password reset code is {code}.\n\n"
        f"It expires in {settings.RESET_CODE_MINUTES} minutes. If you didn't ask for this, ignore this email."
    )
    try:
        with smtplib.SMTP(settings.SMTP_HOST, settings.SMTP_PORT, timeout=15) as smtp:
            smtp.starttls()
            if settings.SMTP_USER:
                smtp.login(settings.SMTP_USER, settings.SMTP_PASSWORD or "")
            smtp.send_message(msg)
    except Exception:  # never leak mail errors to the caller (it would reveal the account exists)
        log.exception("Could not send reset code email")
