<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class CoreSmokeTest extends TestCase
{
    use RefreshDatabase;

    public function test_home_page_loads_for_a_guest(): void
    {
        $this->get('/')->assertOk()->assertSee('Rigauth')->assertSee('Sign in with EVE Online');
    }

    public function test_laravel_health_endpoint_is_available(): void
    {
        $this->get('/up')->assertOk();
    }

    public function test_eve_sso_requires_configuration_before_redirecting(): void
    {
        config(['services.eve.client_id' => null, 'services.eve.redirect_uri' => null]);
        $this->get('/auth/eve')->assertServiceUnavailable();
    }

    public function test_eve_sso_redirect_uses_a_session_bound_state(): void
    {
        config([
            'services.eve.client_id' => 'test-client-id',
            'services.eve.redirect_uri' => 'https://rigauth.example.com/auth/eve/callback',
            'services.eve.scopes' => [],
        ]);
        $response = $this->get('/auth/eve');
        $response->assertRedirect();
        $redirect = parse_url($response->headers->get('Location'));
        parse_str($redirect['query'] ?? '', $query);
        $this->assertSame('test-client-id', $query['client_id'] ?? null);
        $this->assertSame('https://rigauth.example.com/auth/eve/callback', $query['redirect_uri'] ?? null);
        $this->assertNotEmpty($query['state'] ?? null);
        $this->assertSame($query['state'], session('eve_sso_state'));
    }

    public function test_callback_rejects_a_state_that_does_not_match_the_session(): void
    {
        $this->withSession(['eve_sso_state' => 'expected-state'])
            ->get('/auth/eve/callback?code=authorization-code&state=wrong-state')
            ->assertBadRequest();
    }

    public function test_callback_creates_an_authenticated_user_and_encrypts_tokens(): void
    {
        config([
            'services.eve.client_id' => 'test-client-id',
            'services.eve.client_secret' => 'test-client-secret',
            'services.eve.redirect_uri' => 'https://rigauth.example.com/auth/eve/callback',
            'services.eve.admin_character_ids' => [123456],
        ]);
        Http::fake([
            'login.eveonline.com/v2/oauth/token' => Http::response([
                'access_token' => 'access-token-secret',
                'refresh_token' => 'refresh-token-secret',
                'expires_in' => 1200,
            ]),
            'login.eveonline.com/oauth/verify' => Http::response([
                'CharacterID' => 123456,
                'CharacterName' => 'Test Capsuleer',
                'CharacterOwnerHash' => 'owner-hash-secret',
                'Scopes' => 'esi-assets.read_assets.v1',
            ]),
        ]);
        $response = $this->withSession(['eve_sso_state' => 'valid-state'])
            ->get('/auth/eve/callback?code=authorization-code&state=valid-state');
        $response->assertRedirect(route('home'));
        $this->assertAuthenticated();
        $user = User::query()->where('character_id', 123456)->firstOrFail();
        $this->assertSame('Test Capsuleer', $user->character_name);
        $this->assertTrue($user->is_admin);
        $this->assertSame('access-token-secret', $user->access_token);
        $this->assertSame('refresh-token-secret', $user->refresh_token);
        $this->assertSame('owner-hash-secret', $user->character_owner_hash);
        $this->assertNotSame('access-token-secret', $user->getRawOriginal('access_token'));
        $this->assertNotSame('refresh-token-secret', $user->getRawOriginal('refresh_token'));
        $this->assertNotSame('owner-hash-secret', $user->getRawOriginal('character_owner_hash'));
    }
    public function test_admin_access_is_revoked_when_character_is_removed_from_admin_allowlist(): void
    {
        User::create([
            'character_id' => 654321,
            'character_name' => 'Former Admin',
            'character_owner_hash' => 'old-owner-hash',
            'access_token' => 'old-access-token',
            'refresh_token' => 'old-refresh-token',
            'token_expires_at' => now()->addMinutes(10),
            'scopes' => [],
            'is_admin' => true,
        ]);

        config([
            'services.eve.client_id' => 'test-client-id',
            'services.eve.client_secret' => 'test-client-secret',
            'services.eve.redirect_uri' => 'https://auth.triglavianconsortium.com/auth/eve/callback',
            'services.eve.admin_character_ids' => [],
        ]);

        Http::fake([
            'login.eveonline.com/v2/oauth/token' => Http::response([
                'access_token' => 'new-access-token',
                'refresh_token' => 'new-refresh-token',
                'expires_in' => 1200,
            ]),
            'login.eveonline.com/oauth/verify' => Http::response([
                'CharacterID' => 654321,
                'CharacterName' => 'Former Admin',
                'CharacterOwnerHash' => 'new-owner-hash',
                'Scopes' => '',
            ]),
        ]);

        $this->withSession(['eve_sso_state' => 'valid-state'])
            ->get('/auth/eve/callback?code=authorization-code&state=valid-state')
            ->assertRedirect(route('home'));

        $this->assertFalse(User::query()->where('character_id', 654321)->firstOrFail()->is_admin);
    }

}
