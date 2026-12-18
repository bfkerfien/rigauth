<?php
namespace App\Http\Controllers;
use App\Models\User;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use Symfony\Component\HttpKernel\Exception\BadRequestHttpException;
use Symfony\Component\HttpKernel\Exception\UnauthorizedHttpException;
class EveSsoController
{
    public function redirect(Request $request):RedirectResponse
    {
        $clientId=config('services.eve.client_id');$redirectUri=config('services.eve.redirect_uri');
        abort_unless($clientId && $redirectUri,503,'EVE SSO is not configured.');
        $state=Str::random(64);$request->session()->put('eve_sso_state',$state);
        $query=http_build_query(['response_type'=>'code','redirect_uri'=>$redirectUri,'client_id'=>$clientId,'scope'=>implode(' ',config('services.eve.scopes',[])),'state'=>$state]);
        return redirect('https://login.eveonline.com/v2/oauth/authorize/?'.$query);
    }
    public function callback(Request $request):RedirectResponse
    {
        if($request->filled('error')) throw new UnauthorizedHttpException('EVE SSO',$request->string('error_description')->toString() ?: 'EVE authorization was denied.');
        $expected=$request->session()->pull('eve_sso_state');
        if(!$expected || !hash_equals($expected,$request->string('state')->toString())) throw new BadRequestHttpException('Invalid or expired SSO state.');
        $code=$request->string('code')->toString();abort_if($code==='',400,'Authorization code is missing.');
        $clientId=config('services.eve.client_id');$clientSecret=config('services.eve.client_secret');$redirectUri=config('services.eve.redirect_uri');
        abort_unless($clientId && $clientSecret && $redirectUri,503,'EVE SSO is not configured.');
        $token=Http::timeout(15)->connectTimeout(5)->asForm()->withBasicAuth($clientId,$clientSecret)->acceptJson()->post('https://login.eveonline.com/v2/oauth/token',['grant_type'=>'authorization_code','code'=>$code])->throw()->json();
        $accessToken=$token['access_token'] ?? null;abort_unless(is_string($accessToken) && $accessToken!=='',502,'EVE SSO did not return an access token.');
        $identity=Http::timeout(15)->connectTimeout(5)->withToken($accessToken)->acceptJson()->get('https://login.eveonline.com/oauth/verify')->throw()->json();
        $characterId=(int)($identity['CharacterID'] ?? 0);$characterName=$identity['CharacterName'] ?? null;$ownerHash=$identity['CharacterOwnerHash'] ?? null;
        abort_unless($characterId>0 && is_string($characterName) && is_string($ownerHash),502,'EVE SSO returned an invalid character identity.');
        $adminIds=array_map('intval',config('services.eve.admin_character_ids',[]));
        $user=User::firstOrNew(['character_id'=>$characterId]);
        $user->character_name=$characterName;$user->character_owner_hash=$ownerHash;$user->access_token=$accessToken;
        $user->refresh_token=$token['refresh_token'] ?? $user->refresh_token;
        $user->token_expires_at=now()->addSeconds((int)($token['expires_in'] ?? 1200));
        $user->scopes=preg_split('/[\s,]+/',trim((string)($identity['Scopes'] ?? ''))) ?: [];
        $user->is_admin=in_array($characterId,$adminIds,true);
        $user->save();Auth::login($user,true);$request->session()->regenerate();
        return redirect()->intended(route('home'));
    }
    public function logout(Request $request):RedirectResponse
    {
        Auth::logout();$request->session()->invalidate();$request->session()->regenerateToken();
        return redirect()->route('home');
    }
}
