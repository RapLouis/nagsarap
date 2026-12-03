<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Delete Account &amp; Data – 4ttend</title>
    <style>
        :root {
            --navy: #080878;
            --gold: #FFC800;
            --text: #0F172A;
            --muted: #475569;
            --border: #E2E8F0;
            --bg: #F8FAFC;
        }
        * { box-sizing: border-box; }
        body {
            margin: 0;
            font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
            background: var(--bg);
            color: var(--text);
            line-height: 1.6;
        }
        .header {
            background: var(--navy);
            color: #fff;
            padding: 20px 24px;
            border-bottom: 3px solid var(--gold);
        }
        .header-inner {
            max-width: 760px;
            margin: 0 auto;
            display: flex;
            align-items: center;
            justify-content: space-between;
        }
        .brand {
            font-weight: 800;
            font-size: 18px;
            letter-spacing: -0.02em;
        }
        .brand span { color: var(--gold); }
        .container {
            max-width: 760px;
            margin: 32px auto 64px;
            padding: 0 20px;
        }
        h1 {
            font-size: 26px;
            font-weight: 800;
            color: var(--navy);
            margin: 0 0 6px;
            letter-spacing: -0.02em;
        }
        .subtitle {
            color: var(--muted);
            font-size: 14px;
            margin: 0 0 24px;
        }
        .card {
            background: #fff;
            border: 1px solid var(--border);
            border-radius: 14px;
            padding: 22px 24px;
            margin-bottom: 18px;
            box-shadow: 0 2px 8px rgba(15, 23, 42, 0.03);
        }
        .card h2 {
            font-size: 17px;
            font-weight: 700;
            color: var(--navy);
            margin: 0 0 12px;
        }
        .notice {
            background: #FEFCE8;
            border: 1px solid #FDE047;
            color: #713F12;
            border-radius: 10px;
            padding: 12px 14px;
            font-size: 13.5px;
            margin-bottom: 14px;
        }
        ol, ul {
            margin: 0;
            padding-left: 20px;
            font-size: 14.5px;
        }
        li { margin-bottom: 8px; }
        .contact-box {
            background: #F1F5F9;
            border: 1px solid var(--border);
            border-radius: 10px;
            padding: 14px 16px;
            margin-top: 14px;
            display: flex;
            flex-wrap: wrap;
            align-items: center;
            justify-content: space-between;
            gap: 12px;
        }
        .contact-label {
            font-size: 11px;
            font-weight: 700;
            text-transform: uppercase;
            letter-spacing: 0.05em;
            color: var(--muted);
            display: block;
        }
        .contact-email {
            font-size: 15px;
            font-weight: 700;
            color: var(--navy);
            text-decoration: none;
        }
        .btn-contact {
            display: inline-block;
            background: var(--navy);
            color: #fff;
            text-decoration: none;
            font-size: 13.5px;
            font-weight: 700;
            padding: 10px 16px;
            border-radius: 9px;
        }
        .btn-contact:hover { opacity: 0.92; }
    </style>
</head>
<body>
    <header class="header">
        <div class="header-inner">
            <div class="brand">4<span>ttend</span></div>
            <div style="font-size: 12.5px; opacity: 0.85;">Account &amp; Data Management</div>
        </div>
    </header>

    <main class="container">
        <h1>Delete Your 4ttend Account and Associated Data</h1>
        <p class="subtitle">App Name: <strong>Attend</strong>: Student Attendance</p>

        <div class="card">
            <h2>How to Delete Your Account</h2>
            <div class="notice">
                <strong>Administrator-Managed Accounts:</strong> 4ttend does not have an online approval submission form or automated self-deletion. Only an authorized system administrator can delete user accounts upon request.
            </div>
            <ol>
                <li>
                    <strong>In the 4ttend App:</strong> Open <strong>Profile</strong>, tap <strong>Delete Account</strong> to view the administrator contact details, and reach out to request removal.
                </li>
                <li>
                    <strong>Contact the System Administrator Directly:</strong> Send a deletion request using the email below and include your <strong>Full Name</strong>, <strong>Student Number</strong>, and <strong>Registered Email Address</strong> so the administrator can locate and delete your account.
                </li>
            </ol>

            <div class="contact-box">
                <div>
                    <span class="contact-label">System Administrator Email</span>
                    <a class="contact-email" href="mailto:admin@cabiebies.tech?subject=4ttend%20Account%20Deletion%20Request">
                        raphaelgabion77@gmail.com
                    </a>
                </div>
                <a class="btn-contact" href="mailto:raphaelgabion77@gmail.com?subject=4ttend%20Account%20Deletion%20Request&body=Full%20Name%3A%0AStudent%20Number%3A%0ARegistered%20Email%3A%0A%0APlease%20permanently%20delete%20my%204ttend%20account%20and%20associated%20data.">
                    Contact Admin to Delete Account
                </a>
            </div>
        </div>

        <div class="card">
            <h2>What Data Is Deleted vs. Retained</h2>
            <ul>
                <li>
                    <strong>Deleted:</strong> Your user account profile, authentication credentials, stored biometric/facial recognition templates or embeddings, and personal attendance records tied to your account.
                </li>
                <li>
                    <strong>Retained &amp; Retention Period:</strong> Minimal security/audit logs or anonymized aggregate records may be retained where required for system security, fraud/abuse prevention, or institutional compliance for up to 30 days (or as required by applicable policy), after which they are purged.
                </li>
                <li>
                    <strong>Processing Time:</strong> Once you contact the system administrator and verify your identity, your account and associated data are deleted within 30 days.
                </li>
            </ul>
        </div>
    </main>
</body>
</html>