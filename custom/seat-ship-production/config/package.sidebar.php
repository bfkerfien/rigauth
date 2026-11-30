<?php

return [
    'ship_production' => [
        'name' => 'ship production',
        'label' => 'Ship Production',
        'plural' => true,
        'icon' => 'fas fa-industry',
        'route_segment' => 'production',
        'entries' => [
            [
                'name' => 'bustard production',
                'label' => 'Bustard',
                'icon' => 'fas fa-industry',
                'route' => 'ship-production::production.bustard',
            ],
            [
                'name' => 'crane production',
                'label' => 'Crane',
                'icon' => 'fas fa-industry',
                'route' => 'ship-production::production.crane',
            ],
        ],
    ],
];
