<?php

namespace Tests\Feature;

use Tests\TestCase;

class CoreSmokeTest extends TestCase
{
    public function test_home_page_loads_for_a_guest(): void
    {
        $this->get('/')
            ->assertOk()
            ->assertSee('Rigauth')
            ->assertSee('Sign in with EVE Online');
    }

    public function test_laravel_health_endpoint_is_available(): void
    {
        $this->get('/up')->assertOk();
    }

    public function test_eve_sso_requires_configuration_before_redirecting(): void
    {
        config([
            'services.eve.client_id' => null,
            'services.eve.redirect_uri' => null,
        ]);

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
}
