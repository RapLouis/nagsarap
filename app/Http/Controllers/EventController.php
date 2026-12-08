<?php

namespace App\Http\Controllers;

use App\Models\Event;
use App\Models\Student;
use App\Services\FcmPushService;
use Carbon\Carbon;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;
use Inertia\Inertia;
use Inertia\Response;

class EventController extends Controller
{
    private function parseDateInput(?string $date): string
    {
        if (empty($date)) {
            return now()->format('Y-m-d');
        }

        if (preg_match('/^\d{4}-\d{2}-\d{2}$/', $date)) {
            return $date;
        }

        try {
            if (str_contains($date, '/')) {
                $parts = explode('/', $date);
                if (count($parts) === 3) {
                    if (strlen($parts[0]) === 4) {
                        return Carbon::createFromFormat('Y/m/d', $date)->format('Y-m-d');
                    }
                    try {
                        return Carbon::createFromFormat('d/m/Y', $date)->format('Y-m-d');
                    } catch (\Throwable $inner) {
                        return Carbon::createFromFormat('m/d/Y', $date)->format('Y-m-d');
                    }
                }
            }
            return Carbon::parse($date)->format('Y-m-d');
        } catch (\Throwable $e) {
            return Carbon::parse($date)->format('Y-m-d');
        }
    }

    /**
     * Normalize slot payloads so disabled morning/afternoon sessions have null time windows.
     */
    private function sanitizeSlots(array $slots): array
    {
        return array_map(function ($slot) {
            $morningEnabled = array_key_exists('morning_enabled', $slot)
                ? (bool) $slot['morning_enabled']
                : (array_key_exists('has_morning', $slot)
                    ? (bool) $slot['has_morning']
                    : (!empty($slot['morning_time_in_start']) || !empty($slot['time_in_start'])));

            $afternoonEnabled = array_key_exists('afternoon_enabled', $slot)
                ? (bool) $slot['afternoon_enabled']
                : (array_key_exists('has_afternoon', $slot)
                    ? (bool) $slot['has_afternoon']
                    : (!empty($slot['afternoon_time_in_start']) || !empty($slot['afternoon_time_out_start'])));

            return [
                'morning_enabled'          => $morningEnabled,
                'afternoon_enabled'        => $afternoonEnabled,
                'has_morning'              => $morningEnabled,
                'has_afternoon'            => $afternoonEnabled,
                'morning_time_in_start'    => $morningEnabled ? ($slot['morning_time_in_start'] ?? $slot['time_in_start'] ?? null) : null,
                'morning_time_in_end'      => $morningEnabled ? ($slot['morning_time_in_end'] ?? $slot['time_in_end'] ?? null) : null,
                'morning_time_out_start'   => $morningEnabled ? ($slot['morning_time_out_start'] ?? $slot['time_out_start'] ?? null) : null,
                'morning_time_out_end'     => $morningEnabled ? ($slot['morning_time_out_end'] ?? $slot['time_out_end'] ?? null) : null,
                'afternoon_time_in_start'  => $afternoonEnabled ? ($slot['afternoon_time_in_start'] ?? null) : null,
                'afternoon_time_in_end'    => $afternoonEnabled ? ($slot['afternoon_time_in_end'] ?? null) : null,
                'afternoon_time_out_start' => $afternoonEnabled ? ($slot['afternoon_time_out_start'] ?? null) : null,
                'afternoon_time_out_end'   => $afternoonEnabled ? ($slot['afternoon_time_out_end'] ?? null) : null,
                // Keep legacy keys aligned with morning window
                'time_in_start'            => $morningEnabled ? ($slot['time_in_start'] ?? $slot['morning_time_in_start'] ?? null) : null,
                'time_in_end'              => $morningEnabled ? ($slot['time_in_end'] ?? $slot['morning_time_in_end'] ?? null) : null,
                'time_out_start'           => $morningEnabled ? ($slot['time_out_start'] ?? $slot['morning_time_out_start'] ?? null) : null,
                'time_out_end'             => $morningEnabled ? ($slot['time_out_end'] ?? $slot['morning_time_out_end'] ?? null) : null,
            ];
        }, $slots);
    }

    public function index(Request $request): Response
    {
        $search    = $request->input('search');
        $activeTab = $request->input('tab', 'ongoing');

        $query = Event::with('days')
            ->when($search, function ($q) use ($search) {
                $q->where(function ($sub) use ($search) {
                    $sub->where('title', 'like', "%{$search}%")
                        ->orWhere('location', 'like', "%{$search}%")
                        ->orWhere('description', 'like', "%{$search}%");
                });
            });

        $eventsQuery = clone $query;

        switch ($activeTab) {
            case 'ongoing':
                $eventsQuery->ongoing()
                            ->whereDate('event_date', Carbon::today());
                break;
            case 'upcoming':
                $eventsQuery->upcoming();
                break;
            case 'completed':
                $eventsQuery->completed();
                break;
            case 'pending':
                $eventsQuery->pending();
                break;
            case 'declined':
                $eventsQuery->declined();
                break;
            default:
                $eventsQuery->ongoing()
                            ->whereDate('event_date', Carbon::today());
                break;
        }

        $events = $eventsQuery->orderBy('created_at', 'desc')
                            ->paginate(10)
                            ->withQueryString();

        $events->getCollection()->transform(function ($event) {
            $event->schedules = $event->days->map(function ($day) {
                return [
                    'date'  => $day->event_date->format('Y-m-d'),
                    'slots' => $day->slots ?? [],
                ];
            });

            return $event;
        });

        $counts = [
            'ongoing'   => Event::ongoing()->whereDate('event_date', Carbon::today())->count(),
            'upcoming'  => Event::upcoming()->count(),
            'completed' => Event::completed()->count(),
            'pending'   => Event::pending()->count(),
            'declined'  => Event::declined()->count(),
        ];

        $venues = Event::whereNotNull('location')
            ->where('location', '!=', '')
            ->select('location', 'latitude', 'longitude', 'radius_meters')
            ->distinct()
            ->get();

        $availableSections = Student::select('degree', 'year_section')
            ->distinct()
            ->whereNotNull('degree')
            ->whereNotNull('year_section')
            ->get()
            ->map(function ($student) {
                return trim("{$student->degree} - {$student->year_section}");
            })
            ->unique()
            ->values();

        return Inertia::render('admin/Events', [
            'events'            => $events,
            'counts'            => $counts,
            'venues'            => $venues,
            'availableSections' => $availableSections,
            'filters'           => [
                'search' => $search ?? '',
                'tab'    => $activeTab,
            ],
        ]);
    }

    public function store(Request $request, FcmPushService $pushService)
    {
        $validated = $request->validate([
            'title'                                       => ['required', 'string', 'max:150'],
            'description'                                 => ['nullable', 'string'],
            'target_scope'                                => ['required', Rule::in(['all', 'section'])],
            'target_sections'                             => ['nullable', 'array'],
            'event_date'                                  => ['required', 'string'],
            'event_end_date'                              => ['nullable', 'string'],
            'schedules'                                   => ['required', 'array', 'min:1'],
            'schedules.*.date'                            => ['required', 'string'],
            'schedules.*.slots'                           => ['required', 'array', 'min:1'],
            'schedules.*.slots.*.morning_enabled'         => ['nullable', 'boolean'],
            'schedules.*.slots.*.afternoon_enabled'       => ['nullable', 'boolean'],
            'schedules.*.slots.*.has_morning'             => ['nullable', 'boolean'],
            'schedules.*.slots.*.has_afternoon'           => ['nullable', 'boolean'],
            'schedules.*.slots.*.morning_time_in_start'   => ['nullable'],
            'schedules.*.slots.*.morning_time_in_end'     => ['nullable'],
            'schedules.*.slots.*.morning_time_out_start'  => ['nullable'],
            'schedules.*.slots.*.morning_time_out_end'    => ['nullable'],
            'schedules.*.slots.*.afternoon_time_in_start' => ['nullable'],
            'schedules.*.slots.*.afternoon_time_in_end'   => ['nullable'],
            'schedules.*.slots.*.afternoon_time_out_start'=> ['nullable'],
            'schedules.*.slots.*.afternoon_time_out_end'  => ['nullable'],
            'schedules.*.slots.*.time_in_start'           => ['nullable'],
            'schedules.*.slots.*.time_in_end'             => ['nullable'],
            'schedules.*.slots.*.time_out_start'          => ['nullable'],
            'schedules.*.slots.*.time_out_end'            => ['nullable'],
            'location'                                    => ['nullable', 'string', 'max:100'],
            'is_geofenced'                                => ['boolean'],
            'geofence_type'                               => ['nullable', Rule::in(['radius', 'polygon'])],
            'latitude'                                    => ['nullable', 'required_if:is_geofenced,true', 'numeric', 'between:-90,90'],
            'longitude'                                   => ['nullable', 'required_if:is_geofenced,true', 'numeric', 'between:-180,180'],
            'radius_meters'                               => ['nullable', 'integer', 'min:10', 'max:5000'],
            'geofence_polygon'                            => ['nullable', 'required_if:geofence_type,polygon', 'array', 'min:3'],
            'approval_status'                             => ['nullable', Rule::in(['approved', 'pending', 'declined'])],
            'is_active'                                   => ['boolean'],
        ]);

        if ($validated['target_scope'] === 'section' && !empty($validated['target_sections'])) {
            foreach ($validated['schedules'] as $schedule) {
                $scheduleDate = $this->parseDateInput($schedule['date']);

                $conflictingEvent = Event::where('event_date', $scheduleDate)
                    ->where('target_scope', 'section')
                    ->get()
                    ->first(function ($existingEvent) use ($validated) {
                        return !empty(array_intersect($existingEvent->target_sections ?? [], $validated['target_sections']));
                    });

                if ($conflictingEvent) {
                    return back()->withErrors([
                        'target_sections' => "Scheduling conflict: One or more selected sections are already booked for '{$conflictingEvent->title}' on {$scheduleDate}."
                    ])->withInput();
                }
            }
        }

        $isGeofenced  = $request->boolean('is_geofenced', false);
        $geofenceType = $validated['geofence_type'] ?? 'radius';
        $user         = $request->user();
        $isAdmin      = $user && (($user->is_admin ?? false) || in_array($user->role ?? '', ['admin', 'super_admin']));

        foreach ($validated['schedules'] as $index => $schedule) {
            $dayNumber    = $index + 1;
            $totalDays    = count($validated['schedules']);
            $scheduleDate = $this->parseDateInput($schedule['date']);

            $eventTitle = $totalDays > 1
                ? "{$validated['title']} (Day {$dayNumber} - {$scheduleDate})"
                : $validated['title'];

            $event = Event::create([
                'title'            => $eventTitle,
                'description'      => $validated['description'] ?? null,
                'target_scope'     => $validated['target_scope'],
                'target_sections'  => $validated['target_scope'] === 'section' ? ($validated['target_sections'] ?? []) : null,
                'event_date'       => $scheduleDate,
                'event_end_date'   => $scheduleDate,
                'location'         => $validated['location'] ?? null,
                'is_geofenced'     => $isGeofenced,
                'geofence_type'    => $isGeofenced ? $geofenceType : 'radius',
                'latitude'         => $isGeofenced ? ($validated['latitude'] ?? null) : null,
                'longitude'        => $isGeofenced ? ($validated['longitude'] ?? null) : null,
                'radius_meters'    => $isGeofenced ? ($validated['radius_meters'] ?? 100) : 100,
                'geofence_polygon' => ($isGeofenced && $geofenceType === 'polygon') ? $validated['geofence_polygon'] : null,
                'approval_status'  => $isAdmin ? 'approved' : 'pending',
                'is_active'        => $request->boolean('is_active', true),
            ]);

            $event->days()->create([
                'event_date' => $scheduleDate,
                'slots'      => $this->sanitizeSlots($schedule['slots']),
            ]);

            $pushService->notifyStudentsForEvent($event, 'created');
        }

        return back()->with('message', 'Multi-day events successfully created as separate daily records!');
    }

    public function update(Request $request, Event $event, FcmPushService $pushService)
    {
        $validated = $request->validate([
            'title'                                       => ['required', 'string', 'max:150'],
            'description'                                 => ['nullable', 'string'],
            'target_scope'                                => ['required', Rule::in(['all', 'section'])],
            'target_sections'                             => ['nullable', 'array'],
            'event_date'                                  => ['required', 'string'],
            'event_end_date'                              => ['nullable', 'string'],
            'schedules'                                   => ['required', 'array', 'min:1'],
            'schedules.*.date'                            => ['required', 'string'],
            'schedules.*.slots'                           => ['required', 'array', 'min:1'],
            'schedules.*.slots.*.morning_enabled'         => ['nullable', 'boolean'],
            'schedules.*.slots.*.afternoon_enabled'       => ['nullable', 'boolean'],
            'schedules.*.slots.*.has_morning'             => ['nullable', 'boolean'],
            'schedules.*.slots.*.has_afternoon'           => ['nullable', 'boolean'],
            'schedules.*.slots.*.morning_time_in_start'   => ['nullable'],
            'schedules.*.slots.*.morning_time_in_end'     => ['nullable'],
            'schedules.*.slots.*.morning_time_out_start'  => ['nullable'],
            'schedules.*.slots.*.morning_time_out_end'    => ['nullable'],
            'schedules.*.slots.*.afternoon_time_in_start' => ['nullable'],
            'schedules.*.slots.*.afternoon_time_in_end'   => ['nullable'],
            'schedules.*.slots.*.afternoon_time_out_start'=> ['nullable'],
            'schedules.*.slots.*.afternoon_time_out_end'  => ['nullable'],
            'schedules.*.slots.*.time_in_start'           => ['nullable'],
            'schedules.*.slots.*.time_in_end'             => ['nullable'],
            'schedules.*.slots.*.time_out_start'          => ['nullable'],
            'schedules.*.slots.*.time_out_end'            => ['nullable'],
            'location'                                    => ['nullable', 'string', 'max:100'],
            'is_geofenced'                                => ['boolean'],
            'geofence_type'                               => ['nullable', Rule::in(['radius', 'polygon'])],
            'latitude'                                    => ['nullable', 'required_if:is_geofenced,true', 'numeric', 'between:-90,90'],
            'longitude'                                   => ['nullable', 'required_if:is_geofenced,true', 'numeric', 'between:-180,180'],
            'radius_meters'                               => ['nullable', 'integer', 'min:10', 'max:5000'],
            'geofence_polygon'                            => ['nullable', 'required_if:geofence_type,polygon', 'array', 'min:3'],
            'approval_status'                             => ['required', Rule::in(['approved', 'pending', 'declined'])],
            'is_active'                                   => ['boolean'],
        ]);

        if ($validated['target_scope'] === 'section' && !empty($validated['target_sections'])) {
            foreach ($validated['schedules'] as $schedule) {
                $scheduleDate = $this->parseDateInput($schedule['date']);

                $conflictingEvent = Event::where('event_date', $scheduleDate)
                    ->where('event_id', '!=', $event->event_id)
                    ->where('target_scope', 'section')
                    ->get()
                    ->first(function ($existingEvent) use ($validated) {
                        return !empty(array_intersect($existingEvent->target_sections ?? [], $validated['target_sections']));
                    });

                if ($conflictingEvent) {
                    return back()->withErrors([
                        'target_sections' => "Scheduling conflict: One or more selected sections are already booked for '{$conflictingEvent->title}' on {$scheduleDate}."
                    ])->withInput();
                }
            }
        }

        $wasApproved  = $event->approval_status === 'approved' && $event->is_active;
        $isGeofenced  = $request->boolean('is_geofenced', false);
        $geofenceType = $validated['geofence_type'] ?? 'radius';

        $event->update([
            'title'            => $validated['title'],
            'description'      => $validated['description'] ?? null,
            'target_scope'     => $validated['target_scope'],
            'target_sections'  => $validated['target_scope'] === 'section' ? ($validated['target_sections'] ?? []) : null,
            'event_date'       => $this->parseDateInput($validated['event_date']),
            'event_end_date'   => isset($validated['event_end_date']) ? $this->parseDateInput($validated['event_end_date']) : null,
            'location'         => $validated['location'] ?? null,
            'is_geofenced'     => $isGeofenced,
            'geofence_type'    => $isGeofenced ? $geofenceType : 'radius',
            'latitude'         => $isGeofenced ? ($validated['latitude'] ?? $event->latitude) : null,
            'longitude'        => $isGeofenced ? ($validated['longitude'] ?? $event->longitude) : null,
            'radius_meters'    => $isGeofenced ? ($validated['radius_meters'] ?? 100) : 100,
            'geofence_polygon' => ($isGeofenced && $geofenceType === 'polygon') ? $validated['geofence_polygon'] : null,
            'approval_status'  => $validated['approval_status'],
            'is_active'        => $request->boolean('is_active', true),
        ]);

        $event->days()->delete();

        foreach ($validated['schedules'] as $schedule) {
            $scheduleDate = $this->parseDateInput($schedule['date']);

            $event->days()->create([
                'event_date' => $scheduleDate,
                'slots'      => $this->sanitizeSlots($schedule['slots']),
            ]);
        }

        $event->refresh();
        $pushService->notifyStudentsForEvent($event, $wasApproved ? 'updated' : 'created');

        return back()->with('message', 'Event updated successfully!');
    }

    public function updateStatus(Request $request, Event $event, FcmPushService $pushService)
    {
        $validated = $request->validate([
            'approval_status' => ['required', Rule::in(['approved', 'pending', 'declined'])],
        ]);

        $wasApproved = $event->approval_status === 'approved';
        $event->update(['approval_status' => $validated['approval_status']]);

        if (!$wasApproved && $validated['approval_status'] === 'approved') {
            $pushService->notifyStudentsForEvent($event, 'created');
        }

        return back()->with('message', "Event status updated to {$validated['approval_status']}.");
    }

    public function toggleActive(Event $event, FcmPushService $pushService)
    {
        $event->update(['is_active' => !$event->is_active]);

        if ($event->is_active && $event->approval_status === 'approved') {
            $pushService->notifyStudentsForEvent($event, 'created');
        }

        return back()->with('message', 'Event active status updated!');
    }

    public function destroy(Event $event)
    {
        $event->delete();

        return back()->with('message', 'Event deleted successfully.');
    }
}