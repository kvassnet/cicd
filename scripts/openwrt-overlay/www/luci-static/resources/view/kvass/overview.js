'use strict';
'require view';
'require rpc';
'require ui';
'require poll';
'require dom';

var callStatus = rpc.declare({
	object: 'luci.kvass',
	method: 'status'
});
var callStart = rpc.declare({
	object: 'luci.kvass',
	method: 'start'
});
var callStop = rpc.declare({
	object: 'luci.kvass',
	method: 'stop'
});
var callAutostart = rpc.declare({
	object: 'luci.kvass',
	method: 'set_autostart',
	params: [ 'enabled' ]
});
var callAccess = rpc.declare({
	object: 'luci.kvass',
	method: 'set_access',
	params: [ 'access' ]
});
var callSecret = rpc.declare({
	object: 'luci.kvass',
	method: 'set_secret',
	params: [ 'secret' ]
});
var callPort = rpc.declare({
	object: 'luci.kvass',
	method: 'set_port',
	params: [ 'port' ]
});
var callEnhanced = rpc.declare({
	object: 'luci.kvass',
	method: 'set_enhanced',
	params: [ 'enabled' ]
});
var callGateway = rpc.declare({
	object: 'luci.kvass',
	method: 'set_gateway',
	params: [ 'enabled' ]
});

function notifyError(err) {
	ui.addNotification(null, E('p', {}, [ err && err.message ? err.message : String(err || 'request failed') ]), 'error');
}

function fieldRow(label, node) {
	return E('div', { 'class': 'cbi-value' }, [
		E('label', { 'class': 'cbi-value-title' }, [ label ]),
		E('div', { 'class': 'cbi-value-field' }, [ node ])
	]);
}

return view.extend({
	load: function() {
		return callStatus();
	},

	renderStatus: function(data) {
		data = data || {};
		var running = !!data.running;
		var locked = !!data.gatewayLocked;
		var uiUrl = data.uiUrl || '';
		var gatewayInput = E('input', {
			type: 'checkbox',
			id: 'kvass-gateway',
			checked: data.gateway ? 'checked' : null,
			disabled: (!running || locked) ? 'disabled' : null
		});
		gatewayInput.addEventListener('change', function(ev) {
			if (locked && !ev.target.checked) {
				ev.target.checked = true;
				ui.addNotification(null, E('p', {}, [ _('Gateway mode cannot be turned off on a forwarding device while enhanced mode is on.') ]), 'warning');
				return;
			}
			callGateway(ev.target.checked).then(function(res) {
				if (res && res.ok === false) {
					ev.target.checked = true;
					ui.addNotification(null, E('p', {}, [ res.error || _('Failed to change gateway mode') ]), 'error');
				}
			}).catch(notifyError);
		});

		var enhancedInput = E('input', {
			type: 'checkbox',
			id: 'kvass-enhanced',
			checked: data.enhanced ? 'checked' : null,
			disabled: running ? null : 'disabled'
		});
		enhancedInput.addEventListener('change', function(ev) {
			callEnhanced(ev.target.checked).then(function() {
				return callStatus();
			}).then(function(next) {
				dom.content(document.getElementById('kvass-status'), this.renderStatus(next));
			}.bind(this)).catch(notifyError);
		}.bind(this));

		var autostartInput = E('input', {
			type: 'checkbox',
			checked: data.autostart ? 'checked' : null
		});
		autostartInput.addEventListener('change', function(ev) {
			callAutostart(ev.target.checked).catch(notifyError);
		});

		var accessSelect = E('select', { 'class': 'cbi-input-select' }, [
			E('option', { value: 'local', selected: data.access === 'local' ? 'selected' : null }, [ _('Local only') ]),
			E('option', { value: 'lan', selected: data.access === 'lan' ? 'selected' : null }, [ _('LAN') ]),
			E('option', { value: 'all', selected: data.access === 'all' ? 'selected' : null }, [ _('All interfaces') ])
		]);
		accessSelect.addEventListener('change', function(ev) {
			callAccess(ev.target.value).catch(notifyError);
		});

		var secretInput = E('input', {
			'class': 'cbi-input-text',
			type: 'text',
			value: data.secret || ''
		});
		var portInput = E('input', {
			'class': 'cbi-input-text',
			type: 'number',
			min: '1',
			max: '65535',
			value: String(data.port || 9898)
		});

		return E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, [ _('Kvass') ]),
			E('div', { 'class': 'cbi-map-descr' }, [
				_('Run kvass-core as an OpenWrt app. Status, start/stop, boot autostart, Web UI, secret, and access are managed here.')
			]),
			E('div', { 'class': 'cbi-section' }, [
				fieldRow(_('Status'), E('span', {}, [ running ? _('Running') : _('Stopped') ])),
				fieldRow(_('Service'), E('span', {}, [
					E('button', {
						'class': 'cbi-button cbi-button-apply',
						click: ui.createHandlerFn(this, function() {
							return callStart().catch(notifyError);
						})
					}, [ _('Start') ]),
					' ',
					E('button', {
						'class': 'cbi-button cbi-button-reset',
						click: ui.createHandlerFn(this, function() {
							return callStop().catch(notifyError);
						})
					}, [ _('Stop') ])
				])),
				fieldRow(_('Start on boot'), autostartInput),
				fieldRow(_('Enhanced mode'), enhancedInput),
				fieldRow(_('Gateway mode'), E('div', {}, [
					gatewayInput,
					locked ? E('div', { 'class': 'cbi-value-description' }, [
						_('This device is forwarding. While enhanced mode is on, gateway mode stays enabled and cannot be turned off.')
					]) : ''
				])),
				fieldRow(_('Web UI'), uiUrl ? E('a', { href: uiUrl, target: '_blank', rel: 'noreferrer' }, [ uiUrl ]) : E('em', {}, [ _('Available after the app starts') ])),
				fieldRow(_('Access'), accessSelect),
				fieldRow(_('Secret'), E('div', {}, [
					secretInput,
					' ',
					E('button', {
						'class': 'cbi-button cbi-button-save',
						click: ui.createHandlerFn(this, function() {
							return callSecret(secretInput.value).catch(notifyError);
						})
					}, [ _('Save secret') ])
				])),
				fieldRow(_('Listen port'), E('div', {}, [
					portInput,
					' ',
					E('button', {
						'class': 'cbi-button cbi-button-save',
						click: ui.createHandlerFn(this, function() {
							return callPort(parseInt(portInput.value, 10)).catch(notifyError);
						})
					}, [ _('Save port') ])
				]))
			])
		]);
	},

	render: function(data) {
		var self = this;
		var root = E('div', { id: 'kvass-status' }, [ this.renderStatus(data) ]);
		poll.add(function() {
			return callStatus().then(function(next) {
				dom.content(root, self.renderStatus(next));
			});
		}, 5);
		return root;
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
