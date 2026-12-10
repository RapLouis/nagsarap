<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Account &amp; Data Deletion — Attend: Student Attendance</title>
    <style>
        body {
            font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
            line-height: 1.65;
            color: #1e293b;
            background-color: #f8fafc;
            margin: 0;
            padding: 24px 16px;
        }
        .container {
            max-width: 800px;
            margin: 0 auto;
            background: #ffffff;
            padding: 36px 40px;
            border-radius: 14px;
            border: 1px solid #e2e8f0;
            box-shadow: 0 4px 16px rgba(15, 23, 42, 0.04);
        }
        h1 {
            color: #1b1f5c;
            font-size: 1.75rem;
            margin-top: 0;
            margin-bottom: 6px;
        }
        .meta {
            color: #64748b;
            font-size: 0.9rem;
            margin-bottom: 28px;
            padding-bottom: 16px;
            border-bottom: 1px solid #e2e8f0;
        }
        h2 {
            color: #1b1f5c;
            font-size: 1.15rem;
            margin-top: 28px;
            margin-bottom: 10px;
        }
        p, li {
            font-size: 0.96rem;
            color: #334155;
        }
        ul, ol {
            padding-left: 20px;
        }
        li {
            margin-bottom: 8px;
        }
        .panel {
            background: #f8fafc;
            border: 1px solid #e2e8f0;
            border-radius: 10px;
            padding: 20px 24px;
            margin-top: 12px;
        }
        .form-grid {
            display: grid;
            gap: 14px;
        }
        .form-group label {
            display: block;
            font-size: 0.88rem;
            font-weight: 600;
            color: #1e293b;
            margin-bottom: 5px;
        }
        .form-group input {
            width: 100%;
            box-sizing: border-box;
            padding: 10px 12px;
            border: 1px solid #cbd5e1;
            border-radius: 8px;
            font-size: 0.94rem;
            color: #0f172a;
            background: #ffffff;
            transition: border-color 0.15s ease, box-shadow 0.15s ease;
        }
        .form-group input:focus {
            outline: none;
            border-color: #1b1f5c;
            box-shadow: 0 0 0 3px rgba(27, 31, 92, 0.08);
        }
        .form-actions {
            margin-top: 4px;
            display: flex;
            flex-wrap: wrap;
            align-items: center;
            justify-content: space-between;
            gap: 12px;
        }
        .form-note {
            font-size: 0.84rem;
            color: #64748b;
        }
        .btn-delete {
            background: #b91c1c;
            color: #ffffff;
            border: none;
            border-radius: 8px;
            padding: 10px 18px;
            font-size: 0.92rem;
            font-weight: 600;
            cursor: pointer;
            transition: background-color 0.15s ease, opacity 0.15s ease;
        }
        .btn-delete:hover {
            background: #991b1b;
        }
        .btn-delete:disabled {
            opacity: 0.65;
            cursor: not-allowed;
        }
        .btn-cancel {
            background: #ffffff;
            color: #334155;
            border: 1px solid #cbd5e1;
            border-radius: 8px;
            padding: 10px 16px;
            font-size: 0.92rem;
            font-weight: 600;
            cursor: pointer;
            transition: background-color 0.15s ease, border-color 0.15s ease;
        }
        .btn-cancel:hover {
            background: #f1f5f9;
            border-color: #94a3b8;
        }
        .alert {
            padding: 12px 16px;
            border-radius: 8px;
            font-size: 0.92rem;
            margin-bottom: 20px;
        }
        .alert-success {
            background: #f0fdf4;
            border: 1px solid #bbf7d0;
            color: #166534;
        }
        .alert-error {
            background: #fef2f2;
            border: 1px solid #fecaca;
            color: #991b1b;
        }
        a {
            color: #2563eb;
            text-decoration: none;
        }
        a:hover {
            text-decoration: underline;
        }

        /* Confirmation Modal */
        .modal-backdrop {
            position: fixed;
            inset: 0;
            background: rgba(15, 23, 42, 0.55);
            display: none;
            align-items: center;
            justify-content: center;
            padding: 16px;
            z-index: 1000;
        }
        .modal-backdrop.is-open {
            display: flex;
        }
        .modal-box {
            background: #ffffff;
            border: 1px solid #e2e8f0;
            border-radius: 12px;
            max-width: 440px;
            width: 100%;
            padding: 24px 26px;
            box-shadow: 0 20px 25px -5px rgba(15, 23, 42, 0.16);
        }
        .modal-title {
            color: #0f172a;
            font-size: 1.12rem;
            font-weight: 700;
            margin: 0 0 8px;
        }
        .modal-body {
            color: #334155;
            font-size: 0.93rem;
            line-height: 1.55;
            margin: 0 0 14px;
        }
        .modal-summary {
            background: #f8fafc;
            border: 1px solid #e2e8f0;
            border-radius: 8px;
            padding: 10px 14px;
            font-size: 0.88rem;
            color: #1e293b;
            margin-bottom: 18px;
            display: grid;
            gap: 4px;
        }
        .modal-actions {
            display: flex;
            flex-wrap: wrap;
            justify-content: flex-end;
            gap: 10px;
        }

        @media (max-width: 600px) {
            .container {
                padding: 24px 20px;
            }
            .panel {
                padding: 16px 18px;
            }
            .modal-box {
                padding: 20px;
            }
        }
    </style>
</head>
<body>
    <main class="container">
        <h1>Account &amp; Data Deletion</h1>
        <div class="meta">
            <strong>Application:</strong> Attend: Student Attendance<br>
            <strong>Package Name:</strong> edu.mmsu.ccis.ccis_attendance<br>
            <strong>Developer:</strong> Raphael Louis P. Gabion (4ttnd Development Team, CCIS – MMSU)<br>
            <strong>Effective Date:</strong> November 25, 2026 &bull; <strong>Last Updated:</strong> December 10, 2026
        </div>

        <p>
            This page explains how registered students of <strong>Attend: Student Attendance</strong> ("4ttnd") can permanently delete their user account, facial biometric templates, and associated personal records either through this web portal or inside the mobile application.
        </p>

        @if (session('status'))
            <div class="alert alert-success">{{ session('status') }}</div>
        @endif

        @if ($errors->any())
            <div class="alert alert-error">{{ $errors->first() }}</div>
        @endif

        <h2>1. Self-Service Web Account Deletion</h2>
        <p>
            If you no longer have the mobile application installed, verify your student credentials below to permanently delete your account immediately:
        </p>

        <div class="panel">
            <form id="deleteAccountForm" method="POST" action="{{ url('/delete-account') }}">
                @csrf
                <div class="form-grid">
                    <div class="form-group">
                        <label for="student_number">Student Number (YY-NNNNNN)</label>
                        <input id="student_number" name="student_number" type="text" placeholder="e.g. 22-123456" value="{{ old('student_number') }}" required>
                    </div>
                    <div class="form-group">
                        <label for="email">Registered Email Address</label>
                        <input id="email" name="email" type="email" placeholder="student@example.com" value="{{ old('email') }}" required>
                    </div>
                    <div class="form-group">
                        <label for="password">Current Password</label>
                        <input id="password" name="password" type="password" required>
                    </div>
                    <div class="form-actions">
                        <span class="form-note">Action is immediate and cannot be undone.</span>
                        <button type="submit" id="openDeleteModalBtn" class="btn-delete">Permanently Delete Account</button>
                    </div>
                </div>
            </form>
        </div>

        <h2>2. Alternative Deletion Methods</h2>
        <ul>
            <li>
                <strong>In-App Self-Service Deletion:</strong> Open the 4ttend mobile application, navigate to <strong>Profile</strong>, tap <strong>Delete Account</strong> at the bottom of the screen, enter your current password, and confirm permanent removal.
            </li>
            <li>
                <strong>Email Deletion Request:</strong> If you forgot your password or cannot sign in, email <a href="mailto:raphaelgabion77@gmail.com?subject=4ttend%20Account%20Deletion%20Request&body=Full%20Name%3A%0AStudent%20Number%3A%0ARegistered%20Email%3A%0A%0APlease%20permanently%20delete%20my%204ttend%20account%20and%20associated%20data.">raphaelgabion77@gmail.com</a> with your <strong>Full Name</strong>, <strong>Student Number</strong>, and <strong>Registered Email Address</strong>. Requests are verified and completed within 30 days.
            </li>
        </ul>

        <h2>3. Data Deleted and Retention Policy</h2>
        <ul>
            <li>
                <strong>Immediately Deleted:</strong> Your login credentials, API access tokens, stored facial reference photo, facial recognition embedding, uploaded Form 5 enrollment document (if stored), personal notifications, and personal sanction records.
            </li>
            <li>
                <strong>Retained Data &amp; Retention Period:</strong> Minimal security audit logs or anonymized institutional attendance records may be retained for up to 30 days (or as required by CCIS/MMSU academic record-keeping policy), after which they are purged.
            </li>
        </ul>

        <h2>4. Contact &amp; Privacy Policy</h2>
        <p>
            For assistance with account deletion or data privacy inquiries, contact the development team or review our full <a href="{{ url('/privacy-policy') }}">Privacy Policy</a>:
        </p>

        <div class="panel" style="line-height: 1.6;">
            <div style="margin-bottom: 12px;">
                <strong style="display: block; font-size: 1rem; color: #0f172a; margin-bottom: 2px;">4ttnd Development Team</strong>
                <span style="color: #475569; font-size: 0.92rem;">
                    College of Computing and Information Sciences &bull; Mariano Marcos State University (Batac Main Campus)
                </span>
            </div>
            <hr style="border: 0; border-top: 1px solid #e2e8f0; margin: 12px 0;">
            <div style="display: grid; gap: 6px; font-size: 0.93rem; color: #334155;">
                <div><strong>Email:</strong> <a href="mailto:raphaelgabion77@gmail.com">raphaelgabion77@gmail.com</a></div>
                <div><strong>Phone:</strong> <a href="tel:+639152754174">+63 915 275 4174</a></div>
                <div><strong>Website:</strong> <a href="https://cabiebies.tech" target="_blank" rel="noopener noreferrer">https://cabiebies.tech</a></div>
            </div>
        </div>
    </main>

    <!-- Custom Confirmation Modal -->
    <div id="confirmDeleteModal" class="modal-backdrop" role="dialog" aria-modal="true" aria-labelledby="modalTitle" aria-hidden="true">
        <div class="modal-box">
            <h3 id="modalTitle" class="modal-title">Confirm Permanent Account Deletion</h3>
            <p class="modal-body">
                This will permanently delete your <strong>4ttend</strong> account, stored reference selfie, facial biometric embedding, and associated records. This action cannot be undone.
            </p>
            <div class="modal-summary">
                <div><strong>Student Number:</strong> <span id="confirmStudentNumber"></span></div>
                <div><strong>Email:</strong> <span id="confirmEmail"></span></div>
            </div>
            <div class="modal-actions">
                <button type="button" id="cancelDeleteBtn" class="btn-cancel">Cancel</button>
                <button type="button" id="confirmDeleteBtn" class="btn-delete">Yes, Delete Permanently</button>
            </div>
        </div>
    </div>

    <script>
        (function () {
            const form = document.getElementById('deleteAccountForm');
            const openBtn = document.getElementById('openDeleteModalBtn');
            const modal = document.getElementById('confirmDeleteModal');
            const cancelBtn = document.getElementById('cancelDeleteBtn');
            const confirmBtn = document.getElementById('confirmDeleteBtn');
            const studentNumberInput = document.getElementById('student_number');
            const emailInput = document.getElementById('email');
            const confirmStudentNumber = document.getElementById('confirmStudentNumber');
            const confirmEmail = document.getElementById('confirmEmail');
            let isConfirmed = false;

            function openModal() {
                confirmStudentNumber.textContent = studentNumberInput.value.trim();
                confirmEmail.textContent = emailInput.value.trim();
                modal.classList.add('is-open');
                modal.setAttribute('aria-hidden', 'false');
                cancelBtn.focus();
            }

            function closeModal() {
                modal.classList.remove('is-open');
                modal.setAttribute('aria-hidden', 'true');
                openBtn.focus();
            }

            form.addEventListener('submit', function (e) {
                if (isConfirmed) {
                    return;
                }
                e.preventDefault();
                if (!form.checkValidity()) {
                    form.reportValidity();
                    return;
                }
                openModal();
            });

            cancelBtn.addEventListener('click', closeModal);

            modal.addEventListener('click', function (e) {
                if (e.target === modal) {
                    closeModal();
                }
            });

            document.addEventListener('keydown', function (e) {
                if (e.key === 'Escape' && modal.classList.contains('is-open')) {
                    closeModal();
                }
            });

            confirmBtn.addEventListener('click', function () {
                isConfirmed = true;
                confirmBtn.disabled = true;
                confirmBtn.textContent = 'Deleting...';
                form.submit();
            });
        })();
    </script>
</body>
</html>
