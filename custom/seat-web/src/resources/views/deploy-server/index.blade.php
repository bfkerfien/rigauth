@extends('web::layouts.grids.12')

@section('title', 'Deploy Server')
@section('page_header', 'Deploy Server')
@section('page_description', 'Run approved SeAT deployment scripts on the host server')

@section('full')
  @if (session('success'))
    <div class="alert alert-success">{{ session('success') }}</div>
  @endif
  @if ($errors->any())
    <div class="alert alert-danger">
      <strong>Deployment request failed.</strong>
      <ul class="mb-0">@foreach ($errors->all() as $error)<li>{{ $error }}</li>@endforeach</ul>
    </div>
  @endif

  <div class="alert alert-warning">
    Deployments modify the live SeAT installation and may restart the SeAT front service. Only one deployment can run at a time. The Finance deployment is intentionally not listed because its existing script switches branches and prompts interactively for a database password.
  </div>

  <div class="card">
    <div class="card-header"><h3 class="card-title">Available deployments</h3></div>
    <div class="card-body">
      @foreach ($scripts as $key => $script)
        <div class="d-flex flex-wrap justify-content-between align-items-center border-bottom py-3">
          <div class="mr-3">
            <h5 class="mb-1">{{ $script['label'] }}</h5>
            <div class="text-muted">{{ $script['description'] }}</div>
            <small class="deploy-status text-muted" data-script="{{ $key }}">Checking status…</small>
          </div>
          <form method="POST" action="{{ route('seatcore::deploy-server.run') }}" onsubmit="return confirm('Start the {{ $script['label'] }} deployment on the live server?');">
            @csrf
            <input type="hidden" name="script" value="{{ $key }}">
            <button type="submit" class="btn btn-primary"><i class="fas fa-play mr-1"></i> Deploy {{ $script['label'] }}</button>
          </form>
        </div>
      @endforeach
    </div>
  </div>

  <script>
    (function () {
      const nodes = document.querySelectorAll('.deploy-status');
      async function refresh() {
        for (const node of nodes) {
          const script = node.dataset.script;
          try {
            const response = await fetch(@json(url('/deploy-server/status')) + '/' + encodeURIComponent(script), {
              headers: { 'Accept': 'application/json' },
              credentials: 'same-origin'
            });
            const data = await response.json();
            const state = data.state || 'unknown';
            const details = data.exit_code === null || data.exit_code === undefined ? '' : ' (exit ' + data.exit_code + ')';
            node.textContent = 'Status: ' + state + details + (data.started_at ? ' — started ' + data.started_at : '');
            node.classList.toggle('text-success', state === 'completed');
            node.classList.toggle('text-danger', state === 'failed' || state === 'unavailable');
            node.classList.toggle('text-info', state === 'running');
          } catch (error) {
            node.textContent = 'Status unavailable';
          }
        }
      }
      refresh();
      window.setInterval(refresh, 5000);
    })();
  </script>
@endsection
