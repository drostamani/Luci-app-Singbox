import * as core from 'singbox.core';

export function handle_rpc(method, params) {
	let p = params || {};
	if (method === 'status') {
		return core.get_service_status();
	}
	if (method === 'action') {
		return core.service_action(p.action);
	}
	if (method === 'get_nodes') {
		return { nodes: core.get_active_nodes() };
	}
	if (method === 'update_sub') {
		return core.update_subscription(p.url, p.profile_sec, p.update_route);
	}
	if (method === 'update_all_subs') {
		return core.update_all_profiles(p.update_route);
	}
	if (method === 'test_latency') {
		return core.test_node_latency(p.tag, p.server, p.port);
	}
	if (method === 'get_logs') {
		return { logs: core.get_logs(p.lines) };
	}
	if (method === 'select_node') {
		return core.select_node(p.tag);
	}
	if (method === 'get_features') {
		return core.get_features();
	}
	if (method === 'toggle_feature') {
		return core.toggle_feature(p.feature, p.enable);
	}
	if (method === 'get_core_info') {
		return core.get_core_info();
	}
	if (method === 'check_core_update') {
		return core.check_core_update();
	}
	if (method === 'upgrade_core') {
		return core.upgrade_core(p.target_tag);
	}
	if (method === 'upgrade_panel') {
		return core.upgrade_panel(p.target_tag);
	}
	if (method === 'get_upgrade_status') {
		return core.get_upgrade_status();
	}
	if (method === 'clear_cache') {
		return core.clear_cache();
	}
	if (method === 'test_nat') {
		return core.test_nat(p.server, p.route_type);
	}
	if (method === 'test_dns') {
		return core.test_dns(p.domain, p.server_type);
	}
	if (method === 'get_profiles') {
		return { profiles: core.get_profiles() };
	}
	if (method === 'get_profile_content') {
		return core.get_profile_content(p.profile_sec);
	}
	if (method === 'save_profile_content') {
		return core.save_profile_content(p.profile_sec, p.content);
	}
	if (method === 'activate_profile') {
		return core.activate_profile(p.profile_sec);
	}
	if (method === 'get_connections') {
		return core.get_connections();
	}
	if (method === 'close_connection') {
		return core.close_connection(p.id);
	}
	if (method === 'run_scheduled_updates') {
		return core.run_scheduled_updates();
	}
	if (method === 'run_speed_test') {
		return core.run_speed_test(p.route_type, p.streams, p.target);
	}
	if (method === 'save_profile') {
		return core.save_profile(p.name, p.url, p.id, p.update_route, p.auto_update, p.interval);
	}
	if (method === 'delete_profile') {
		return core.delete_profile(p.name);
	}
	if (method === 'toggle_log') {
		return core.toggle_log(p.enabled);
	}
	if (method === 'save_core_settings') {
		return core.save_core_settings(p.mode, p.log_level, p.log_enabled, p.ipv6_proxy, p.disable_fakeip);
	}
	if (method === 'get_dns_settings') {
		return core.get_dns_settings();
	}
	if (method === 'save_dns_settings') {
		return core.save_dns_settings(p.remote_dns, p.direct_dns, p.dns_strategy, p.dns_hijack);
	}
	if (method === 'get_egress_info') {
		return core.get_egress_info();
	}
	if (method === 'get_proxy_settings') {
		return core.get_proxy_settings();
	}
	if (method === 'save_proxy_settings') {
		return core.save_proxy_settings(p.mixed_port, p.mixed_lan_access, p.mixed_user, p.mixed_pass);
	}
	if (method === 'get_lan_devices') {
		return core.get_lan_devices();
	}
	if (method === 'save_device_policy') {
		return core.save_device_policy(p.mac, p.ip, p.name, p.policy, p.mode, p.node, p.port_mode, p.ports, p.sec);
	}
	if (method === 'delete_device_policy') {
		return core.delete_device_policy(p.mac, p.ip, p.sec);
	}
	return { error: 'Unknown RPC method: ' + method };
};
