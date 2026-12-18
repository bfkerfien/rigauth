<!DOCTYPE html>
<html lang="{{ setting('language') ?: 'en' }}">
  <head>
    <meta charset="utf-8">
    <meta http-equiv="X-UA-Compatible" content="IE=edge">
    <meta name="csrf-token" content="{{ csrf_token() }}">

    <!-- Rigauth monogram favicon; no inherited product artwork. -->
    <link rel="icon" type="image/svg+xml" href="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 64 64'%3E%3Crect width='64' height='64' rx='12' fill='%230e1824'/%3E%3Cpath d='M17 48V16h18c9 0 14 5 14 13 0 6-3 10-8 12l9 7H36l-8-9h-2v9z' fill='%2348c7df'/%3E%3C/svg%3E">

    <title>RIGAUTH | @yield('title', 'Command Interface')</title>

    <!-- Tell the browser to be responsive to screen width -->
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <!-- Bootstrap 4 -->
    <link rel="stylesheet" href="{{ asset('web/css/bootstrap.min.css') }}">
    <!-- Font Awesome -->
    <link rel="stylesheet" href="{{ asset('web/css/all.min.css') }}">
    <!-- Select2 -->
    <link rel="stylesheet" href="{{ asset('web/css/select2.min.css') }}">
    <!-- DataTables -->
    <link rel="stylesheet" href="{{ asset('web/css/datatables.min.css') }}">
    <!-- Theme style -->
    <link rel="stylesheet" href="{{ asset('web/css/adminlte.min.css') }}">
    <!-- Google Font -->
    <link rel="preconnect" href="https://fonts.gstatic.com">
    <link href="https://fonts.googleapis.com/css2?family=Source+Sans+Pro:ital,wght@0,300;0,400;0,700;1,400&display=swap" rel="stylesheet">
    <!-- Base application CSS -->
    <link rel="stylesheet" href="{{ asset('web/css/seat.css') }}">
    <!-- Optional appearance overrides -->
    @if(setting('skin') && file_exists(public_path('web/css/skins/' . setting('skin') . '.css')))
      <link rel="stylesheet" href="{{ asset('web/css/skins/' . setting('skin') . '.css') }}" />
    @endif
    <!-- Custom layout CSS -->
    @if(file_exists(public_path('custom-layout.css')))
      <link rel="stylesheet" href="{{ asset('custom-layout.css') }}"/>
    @endif

    <!-- Rigauth operations-console theme -->
    <style>
:root{--rg-bg:#0b1119;--rg-panel:#111c29;--rg-border:#26394c;--rg-text:#dce7f1;--rg-muted:#8fa3b8;--rg-cyan:#48c7df;--rg-cyan-soft:rgba(72,199,223,.13)}
body{background:var(--rg-bg);color:var(--rg-text);font-family:"Source Sans Pro","Segoe UI",sans-serif}
.main-header.navbar{background:#101a26!important;border-bottom:1px solid var(--rg-border);box-shadow:0 3px 18px rgba(0,0,0,.22)}
.main-header .nav-link,.main-header .navbar-nav .nav-link{color:#c4d3e1!important}.main-header .nav-link:hover{color:var(--rg-cyan)!important}
.main-sidebar{background:#0e1824!important;border-right:1px solid var(--rg-border);box-shadow:8px 0 24px rgba(0,0,0,.18)!important}
.brand-link{min-height:76px;display:flex!important;flex-direction:column;justify-content:center;padding:12px 18px!important;border-bottom:1px solid var(--rg-border)!important;line-height:1.05}
.brand-link .brand-text{margin:0!important;color:#f1f6fb;font-size:1.28rem;font-weight:800!important;letter-spacing:.22em}
.brand-subtitle{margin-top:7px;color:var(--rg-cyan);font-size:.57rem;font-weight:700;letter-spacing:.18em}
.sidebar{padding-top:12px}.nav-sidebar .nav-item{margin:2px 9px}
.nav-sidebar .nav-link{border:1px solid transparent;border-radius:5px;color:#aebfd0!important;padding:10px 12px;transition:background .16s ease,color .16s ease,border-color .16s ease}
.nav-sidebar .nav-link .nav-icon{color:#8299af}.nav-sidebar .nav-link:hover{color:#f4f8fc!important;background:rgba(72,199,223,.08)!important;border-color:rgba(72,199,223,.18)}
.nav-sidebar .nav-link.active{color:#f4fbff!important;background:var(--rg-cyan-soft)!important;border-color:rgba(72,199,223,.28);box-shadow:inset 3px 0 0 var(--rg-cyan)}
.nav-sidebar .nav-link.active .nav-icon{color:var(--rg-cyan)}
.content-wrapper,.main-footer{background:var(--rg-bg)!important;color:var(--rg-text)}.content-header{padding-top:22px}
.content-header h1{color:#edf4fa!important;font-weight:700;letter-spacing:.015em}.content-header h1 small{color:var(--rg-muted)}
.card,.info-box,.small-box,.callout{background:var(--rg-panel)!important;color:var(--rg-text)!important;border:1px solid var(--rg-border)!important;border-radius:7px!important;box-shadow:0 8px 22px rgba(0,0,0,.16)!important}
.card-header{background:rgba(255,255,255,.018)!important;border-bottom:1px solid var(--rg-border)!important;color:#eaf3fa}.card-title{font-weight:700}
.table{color:#cfdae5}.table thead th{color:#91a9bd;background:#142131;border-bottom:1px solid var(--rg-border);text-transform:uppercase;font-size:.76rem;letter-spacing:.07em}
.table td,.table th{border-top-color:var(--rg-border)!important}.table-hover tbody tr:hover{background:rgba(72,199,223,.055);color:#f4f8fc}
.form-control,.custom-select,.input-group-text{color:var(--rg-text)!important;background:#0d1722!important;border-color:#30465b!important}
.form-control:focus,.custom-select:focus{border-color:var(--rg-cyan)!important;box-shadow:0 0 0 .16rem rgba(72,199,223,.14)!important}
.btn-primary{background:#167e99!important;border-color:#219bb8!important}.btn-primary:hover{background:#1998b6!important}
.btn-secondary,.btn-default{color:#d7e3ed!important;background:#26384a!important;border-color:#3a5065!important}
a{color:var(--rg-cyan)}a:hover{color:#8ce7f5}.main-footer{border-top:1px solid var(--rg-border)!important;color:var(--rg-muted)!important}
.dropdown-menu{background:#142131;border:1px solid var(--rg-border);box-shadow:0 12px 28px rgba(0,0,0,.3)}
.dropdown-item{color:#d5e0ea}.dropdown-item:hover{color:#fff;background:rgba(72,199,223,.1)}
.badge-success{background:#267e72}
@media(max-width:767.98px){.brand-link{min-height:64px}.content-header{padding-top:15px}}
</style>

    <!-- view specific head content -->
    @stack('head')

    <!-- HTML5 Shim and Respond.js IE8 support of HTML5 elements and media queries -->
    <!-- WARNING: Respond.js doesn't work if you view the page via file:// -->
    <!--[if lt IE 9]>
    <script src="https://oss.maxcdn.com/html5shiv/3.7.3/html5shiv.min.js"></script>
    <script src="https://oss.maxcdn.com/respond/1.4.2/respond.min.js"></script>
    <![endif]-->
  </head>
  <body class="hold-transition text-sm sidebar-mini layout-fixed {{ setting('sidebar') }}">

  <div class="wrapper">

    <!-- Main Header -->
  @include('web::includes.header')

  <!-- Left side column. contains the logo and sidebar -->
  @include('web::includes.sidebar')

  <!-- Content Wrapper. Contains page content -->
    <div class="content-wrapper">

      <!-- Content Header (Page header) -->
      <section class="content-header">
        <div class="container-fluid">
          <div class="row mb-2">
            <div class="col-sm-6">
              <h1 class="m-0 text-dark">
                @yield('page_header')
                <small>@yield('page_description')</small>
              </h1>
            </div>
          </div>
        </div>
      </section>

      <!-- Main content -->
      <section class="content">
        <div class="container-fluid">

          <!-- Disclaimer Configuration Alerts -->
          @if(config('app.debug', false))
            @can('global.superuser')
              <div class="alert alert-danger" role="alert">
                <h4 class="alert-heading"><i class="fas fa-bug"></i> {{ trans('web::seat.critical') }} !</h4>
                <p>{!! trans('web::seat.debug_disclaimer') !!}</p>
              </div>
            @else
              <div class="alert alert-warning" role="alert">
                <h4 class="alert-heading"><i class="fas fa-bug"></i> {{ trans('web::seat.critical') }} !</h4>
                <p>{!! trans('web::seat.warning_disclaimer') !!}</p>
              </div>
            @endif
          @endif

          <!-- Notifications -->
          @include('web::includes.notifications')

          <!-- Page Content Here -->
          @yield('content')

        </div>
      </section>
      <!-- /.content -->

    </div>
    <!-- /.content-wrapper -->

    <!-- Main Footer -->
    @include('web::includes.footer')

    <!-- Right Sidebar Content -->
    @include('web::includes.right_sidebar')
  </div>
  <!-- ./wrapper -->

  <!-- Le-JavaScript -->

  <!-- jQuery -->
  <script src="{{ asset('web/js/jquery.min.js') }}"></script>
  <!-- Bootstrap -->
  <!--<script src="{{ asset('web/js/bootstrap.min.js') }}"></script>-->
  <script src="{{ asset('web/js/bootstrap.bundle.min.js') }}"></script>
  <!-- Select2 -->
  <script src="{{ asset('web/js/select2.full.min.js') }}"></script>
  <!-- Bootbox -->
  <script src="{{ asset('web/js/bootbox.min.js') }}"></script>
  <!-- jQuery Unveil -->
  <script src="{{ asset('web/js/jquery.unveil.js') }}"></script>
  <!-- DataTables -->
  <script src="{{ asset('web/js/dataTables.min.js') }}"></script>
  <!-- MomentJS -->
  <script src="{{ asset('web/js/moment-with-locales.min.js') }}"></script>
  <!-- ChartJS -->
  <script src="{{ asset('web/js/chart.min.js') }}"></script>
  <!-- Theme JS -->
  <script src="{{ asset('web/js/adminlte.min.js') }}"></script>
  <!-- SeAT JS -->
  <script src="{{ asset('web/js/seat.js') }}"></script>

  {{-- This script is here as we need Laravel to generate the route --}}
  @can('global.queue_manager')
    <script>
      // Periodic Queue Status Updates
      (function worker() {
        $.ajax({
          type    : "get",
          url     : "{{ route('seatcore::queue.status.short') }}",
          success : function (data) {
            $("span#queue_count").text(data.queue_count);
            $("span#error_count").text(data.error_count);
          },
          complete: function () {
            // Schedule the next request when the current one's complete
            setTimeout(worker, {{ config('web.config.queue_status_update_time') }});
          }
        });
      })();
    </script>
  @endcan

  <!-- view specific scripts -->
  @stack('javascript')

  </body>
</html>
