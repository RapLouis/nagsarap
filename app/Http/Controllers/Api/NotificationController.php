<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\StudentNotification;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class NotificationController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $user = $request->user();
        $student = $user?->student;
        $studentId = $student?->student_id ?? $user?->student_id;
        $registeredAt = $user?->created_at ?? $student?->created_at;

        if (!$studentId) {
            return response()->json([
                'success' => true,
                'message' => 'Notifications retrieved successfully.',
                'data' => [],
                'unread_count' => 0,
            ]);
        }

        $items = StudentNotification::where('student_id', $studentId)
            ->when($registeredAt, function ($query) use ($registeredAt) {
                $query->where('created_at', '>=', $registeredAt);
            })
            ->latest()
            ->get();

        return response()->json([
            'success' => true,
            'message' => 'Notifications retrieved successfully.',
            'data' => $items,
            'unread_count' => $items->where('is_read', false)->count(),
        ]);
    }

    public function markAsRead(Request $request, int $notificationId): JsonResponse
    {
        $user = $request->user();
        $student = $user?->student;
        $studentId = $student?->student_id ?? $user?->student_id;
        $registeredAt = $user?->created_at ?? $student?->created_at;

        $notification = StudentNotification::where('notification_id', $notificationId)
            ->where('student_id', $studentId)
            ->when($registeredAt, function ($query) use ($registeredAt) {
                $query->where('created_at', '>=', $registeredAt);
            })
            ->firstOrFail();

        $notification->update([
            'is_read' => true,
            'read_at' => now(),
        ]);

        return response()->json([
            'success' => true,
            'message' => 'Notification marked as read.',
            'data' => $notification->fresh(),
        ]);
    }

    public function markAllAsRead(Request $request): JsonResponse
    {
        $user = $request->user();
        $student = $user?->student;
        $studentId = $student?->student_id ?? $user?->student_id;
        $registeredAt = $user?->created_at ?? $student?->created_at;

        if ($studentId) {
            StudentNotification::where('student_id', $studentId)
                ->when($registeredAt, function ($query) use ($registeredAt) {
                    $query->where('created_at', '>=', $registeredAt);
                })
                ->where('is_read', false)
                ->update([
                    'is_read' => true,
                    'read_at' => now(),
                    'updated_at' => now(),
                ]);
        }

        return response()->json([
            'success' => true,
            'message' => 'All notifications marked as read.',
        ]);
    }
}