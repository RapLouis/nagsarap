<?php

namespace App\Services;

use App\Models\Event;
use App\Models\User;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

class FcmPushService
{
    private const CHANNEL_ID = 'attend_events_high';

    public function notifyStudentsForEvent(Event $event, string $action = 'created'): void
    {
        if (!$event->is_active || $event->approval_status !== 'approved') {
            return;
        }

        $tokens = $this->resolveTargetTokens($event);
        if (empty($tokens)) {
            return;
        }

        $dateLabel = $event->event_date
            ? $event->event_date->format('M j, Y')
            : '';
        $venue = trim((string) ($event->location ?? ''));
        $details = implode(' • ', array_filter([$dateLabel, $venue]));

        if ($action === 'updated') {
            $title = "Event Updated: {$event->title}";
            $body = $details !== ''
                ? "Schedule or details updated ({$details})."
                : 'Event details have been updated. Tap to view.';
        } else {
            $title = "New Event: {$event->title}";
            $body = $details !== ''
                ? "Scheduled for {$details}."
                : 'A new event has been scheduled. Tap to view.';
        }

        $dataPayload = [
            'type'     => $action === 'updated' ? 'event_updated' : 'event_created',
            'event_id' => (string) $event->event_id,
            'screen'   => 'notifications',
        ];

        $this->sendToTokens($tokens, $title, $body, $dataPayload, "event_{$event->event_id}");
    }

    private function resolveTargetTokens(Event $event): array
    {
        $query = User::query()
            ->where('role', 'student')
            ->whereNotNull('fcm_token')
            ->where('fcm_token', '!=', '');

        if ($event->target_scope === 'section') {
            $sections = is_array($event->target_sections)
                ? $event->target_sections
                : (json_decode((string) $event->target_sections, true) ?? []);

            if (empty($sections)) {
                return [];
            }

            $query->whereHas('student', function ($q) use ($sections) {
                $q->whereIn(DB::raw("TRIM(CONCAT(degree, ' - ', year_section))"), $sections);
            });
        }

        return $query->pluck('fcm_token')->unique()->values()->all();
    }

    public function sendToTokens(
        array $tokens,
        string $title,
        string $body,
        array $data = [],
        ?string $collapseTag = null
    ): void {
        $credentials = $this->loadCredentials();
        if (!$credentials) {
            return;
        }

        $accessToken = $this->getGoogleAccessToken($credentials);
        if (!$accessToken) {
            return;
        }

        $projectId = $credentials['project_id'];
        $endpoint = "https://fcm.googleapis.com/v1/projects/{$projectId}/messages:send";

        foreach ($tokens as $token) {
            $message = [
                'token' => $token,
                'notification' => [
                    'title' => $title,
                    'body'  => $body,
                ],
                'data' => array_map('strval', $data),
                'android' => [
                    'priority' => 'HIGH',
                    'notification' => array_filter([
                        'channel_id'   => self::CHANNEL_ID,
                        'sound'        => 'default',
                        'visibility'   => 'PUBLIC',
                        'tag'          => $collapseTag,
                        'click_action' => 'FLUTTER_NOTIFICATION_CLICK',
                    ]),
                ],
                'apns' => [
                    'headers' => [
                        'apns-priority' => '10',
                    ],
                    'payload' => [
                        'aps' => array_filter([
                            'sound'     => 'default',
                            'thread-id' => $collapseTag,
                        ]),
                    ],
                ],
            ];

            try {
                $response = Http::withToken($accessToken)
                    ->timeout(8)
                    ->post($endpoint, ['message' => $message]);

                if (in_array($response->status(), [400, 404], true)) {
                    $errorCode = $response->json('error.details.0.errorCode')
                        ?? $response->json('error.status');

                    if (in_array($errorCode, ['UNREGISTERED', 'INVALID_ARGUMENT', 'NOT_FOUND'], true)) {
                        User::where('fcm_token', $token)->update(['fcm_token' => null]);
                    }
                }
            } catch (\Throwable $e) {
                Log::warning('FCM send failed: ' . $e->getMessage());
            }
        }
    }

    private function loadCredentials(): ?array
    {
        $path = storage_path('app/firebase/service-account.json');
        if (!is_file($path)) {
            Log::warning("Firebase service account JSON missing at {$path}");
            return null;
        }

        $decoded = json_decode((string) file_get_contents($path), true);
        return is_array($decoded) && !empty($decoded['project_id']) ? $decoded : null;
    }

    private function getGoogleAccessToken(array $credentials): ?string
    {
        return Cache::remember('fcm_v1_oauth_token', now()->addMinutes(50), function () use ($credentials) {
            $now = time();
            $header = $this->base64UrlEncode(json_encode(['alg' => 'RS256', 'typ' => 'JWT']));
            $claimSet = $this->base64UrlEncode(json_encode([
                'iss'   => $credentials['client_email'],
                'scope' => 'https://www.googleapis.com/auth/firebase.messaging',
                'aud'   => 'https://oauth2.googleapis.com/token',
                'iat'   => $now,
                'exp'   => $now + 3600,
            ]));

            $unsignedJwt = "{$header}.{$claimSet}";
            $signature = '';

            if (!openssl_sign($unsignedJwt, $signature, $credentials['private_key'], OPENSSL_ALGO_SHA256)) {
                Log::error('Failed to sign Firebase JWT.');
                return null;
            }

            $jwt = "{$unsignedJwt}." . $this->base64UrlEncode($signature);

            $response = Http::asForm()->post('https://oauth2.googleapis.com/token', [
                'grant_type' => 'urn:ietf:params:oauth:grant-type:jwt-bearer',
                'assertion'  => $jwt,
            ]);

            return $response->successful() ? $response->json('access_token') : null;
        });
    }

    private function base64UrlEncode(string $data): string
    {
        return rtrim(strtr(base64_encode($data), '+/', '-_'), '=');
    }
}