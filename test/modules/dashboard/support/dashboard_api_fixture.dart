const upcomingContractId = 'f914c2ad-40b4-43dd-9863-cbce972a5448';

/// HTTP-shaped test data only, never imported by application code.
Map<String, dynamic> dashboardApiFixture({bool advisor = false}) => {
      'alcance': advisor ? 'asesor' : 'global',
      'calculado_en': '2026-12-03T18:00:00Z',
      'periodo': {
        'inicio_local': '2026-11-27',
        'fin_exclusivo_local': '2026-12-04',
        'zona': 'America/Cancun',
      },
      'indicadores': {
        'ingresos_periodo': '1000.05',
        'ingresos_periodo_anterior': '800.04',
        'variacion_periodo_porcentaje': '25.00',
        'pagos_pendientes_validacion': {
          'stock': 8,
          'del_periodo': 2,
          'monto_stock': '127450.25',
          'monto_del_periodo': '20.00',
        },
        'pagos_rechazados': {'stock': 4},
        'contratos_activos': 32,
        'contratos_finalizan_mes': null,
        'por_cobrar_conocido': '88050.00',
        'por_cobrar_completo': true,
        'comisiones_generadas': '164820.37',
        'transferencias_historicas': '9999999.99',
        'comisiones_confirmadas_administrativamente': '200000.00',
      },
      'ingresos_por_servicio': {
        'total_validado': '1000.05',
        'dias': [
          for (final date in ['27', '28', '29', '30'])
            {
              'fecha': '2026-11-$date',
              'monto': date == '27' ? '1000.05' : '0.00'
            },
          for (final date in ['01', '02', '03'])
            {'fecha': '2026-12-$date', 'monto': '0.00'},
        ],
        'servicios': [
          {
            'servicio_id': 20,
            'nombre': 'APD',
            'monto': '250.00',
            'porcentaje': '25.00'
          },
          {
            'servicio_id': 99,
            'nombre': 'Modalidad 10',
            'monto': '200.00',
            'porcentaje': '20.00'
          },
          {
            'servicio_id': 1,
            'nombre': 'Modalidad 40',
            'monto': '500.05',
            'porcentaje': '50.00'
          },
          {
            'servicio_id': 2,
            'nombre': 'M40 Retroactiva',
            'monto': '50.00',
            'porcentaje': '5.00'
          },
        ],
      },
      'cobranza': {
        'al_corte_local': '2026-12-03',
        'pendientes': 42,
        'vencidas': 4,
        'saldo_vencido_conocido': '58900.20',
        'saldos_no_disponibles': 0,
        'total_completo': true,
      },
      'proximos_cobros': {
        'items': [
          {
            'fecha_esperada': '2026-12-04',
            'contrato_id': upcomingContractId,
            'cliente': {'id': 'client-api', 'nombre': 'Cliente API'},
            'servicio': {'id': 1, 'nombre': 'Modalidad 40'},
            'tipo_cobro': {'id': 1, 'nombre': 'Mensualidad'},
            'folio': 'M40202600001',
            'importe_pendiente': '10000.55',
            'numero_pago': 7,
            'cantidad_pagos': 12,
          },
        ],
        'hay_mas': true,
        'limite': 5,
        'next_cursor': 'opaque-cursor',
      },
      'actividad_reciente': {
        'items': [
          {
            'tipo': 'estado_pago',
            'folio': 'M40202600001',
            'ocurrido_en': '2026-12-03T17:48:00Z'
          },
          {
            'tipo': 'evidencia_cargada',
            'folio': 'M40202600001',
            'ocurrido_en': '2026-12-03T17:26:00Z'
          },
          {
            'tipo': 'contrato_creado',
            'folio': 'M40202600001',
            'ocurrido_en': '2026-11-23T21:42:18.420Z'
          },
        ],
        'hay_mas': false,
        'limite': 5,
      },
    };
