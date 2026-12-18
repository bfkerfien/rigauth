<?php

namespace Seat\Web\Http\Controllers;

use Illuminate\Http\JsonResponse;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Http;
use Illuminate\View\View;

class DeployServerController extends Controller
{
    private const SCRIPTS = [
        'rigauth' => ['label' => 'Rigauth', 'description' => 'Deploy every application module, route, view, migration, and background process from main.'],
    ];

    private function hasDeployAccess(Request $request): bool
    {
        $user = $request->user();
        if (!$user) {
            return false;
        }

        // Application account models may expose the EVE character name through either
        // "name" or "character_name", depending on the model/relation version.
        return $user->characters->contains(function ($character) {
            $names = [
                $character->name ?? null,
                $character->character_name ?? null,
            ];

            foreach ($names as $value) {
                $name = mb_strtolower(trim((string) $value));
                if (in_array($name, ['ipowimo', 'turaneau', "turaneau's ghost"], true)) {
                    return true;
                }
            }

            return false;
        });
    }

    private function authorizeCharacter(Request $request): void
    {
        abort_unless(
            $this->hasDeployAccess($request),
            403,
            'The deployment control is restricted to accounts linked to Ipowimo or Turaneau.'
        );
    }

    private function apiUrl(): string
    {
        return rtrim((string) env('RIGAUTH_DEPLOY_API_URL', ''), '/');
    }

    private function signedRequest(string $method, string $path, string $script)
    {
        $url = $this->apiUrl();
        $secret = (string) env('RIGAUTH_DEPLOY_SECRET', '');

        if ($url === '' || $secret === '') {
            abort(503, 'The host deployment runner is not installed. Run deploy/deploy-server-button.sh on the server.');
        }

        $timestamp = (string) time();
        $signature = hash_hmac('sha256', $timestamp . "\n" . $method . "\n" . $path . "\n" . $script, $secret);

        $request = Http::timeout(8)->withHeaders([
            'X-Rigauth-Timestamp' => $timestamp,
            'X-Rigauth-Signature' => $signature,
        ]);

        return $method === 'POST'
            ? $request->post($url . $path, ['script' => $script])
            : $request->get($url . $path);
    }

    public function index(Request $request): View
    {
        $this->authorizeCharacter($request);
        return view('web::deploy-server.index', ['scripts' => self::SCRIPTS]);
    }

    public function run(Request $request): RedirectResponse
    {
        $this->authorizeCharacter($request);
        $validated = $request->validate(['script' => ['required', 'string', 'in:rigauth']]);
        $key = $validated['script'];

        try {
            $response = $this->signedRequest('POST', '/run', $key);
            if ($response->status() === 202) {
                return redirect()->route('seatcore::deploy-server.index')->with('success', self::SCRIPTS[$key]['label'] . ' deployment started.');
            }

            return redirect()->route('seatcore::deploy-server.index')
                ->withErrors(['deploy' => $response->json('message', 'The host deployment runner rejected the request.')]);
        } catch (\Throwable $exception) {
            report($exception);
            return redirect()->route('seatcore::deploy-server.index')
                ->withErrors(['deploy' => 'Could not contact the host deployment runner: ' . $exception->getMessage()]);
        }
    }

    public function status(Request $request, string $script): JsonResponse
    {
        $this->authorizeCharacter($request);
        abort_unless(array_key_exists($script, self::SCRIPTS), 404);

        try {
            $path = '/status?script=' . rawurlencode($script);
            $response = $this->signedRequest('GET', $path, $script);
            return response()->json($response->json() ?? ['state' => 'unavailable'], $response->status());
        } catch (\Throwable $exception) {
            report($exception);
            return response()->json(['state' => 'unavailable', 'message' => 'Host deployment runner is unreachable.'], 503);
        }
    }
}
