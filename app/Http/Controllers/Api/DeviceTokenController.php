<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class DeviceTokenController extends Controller
{
    public function store(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'fcm_token' => ['required', 'string', 'max:512'],
        ]);

        $user = $request->user();

        User::where('fcm_token', $validated['fcm_token'])
            ->where('id', '!=', $user->id)
            ->update(['fcm_token' => null]);

        $user->update(['fcm_token' => $validated['fcm_token']]);

        return response()->json([
            'success' => true,
            'message' => 'Device token registered.',
        ]);
    }

    public function destroy(Request $request): JsonResponse
    {
        $request->user()?->update(['fcm_token' => null]);

        return response()->json([
            'success' => true,
            'message' => 'Device token cleared.',
        ]);
    }
}