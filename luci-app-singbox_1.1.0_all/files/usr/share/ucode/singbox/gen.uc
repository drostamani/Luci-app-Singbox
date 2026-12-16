import * as util from 'singbox.util';
import * as parser from 'singbox.parser';

export function generate_config(opts) {
	let options = opts || {};
	let tproxy_port = options.tproxy_port || 1536;
	let mixed_port = options.mixed_port || 2080;
	let clash_api_port = options.clash_api_port || 9090;
	let bypass_iran = options.bypass_iran !== false;
	let block_ads = options.block_ads !== false;
	let nodes = options.nodes || [];
	let default_node = options.default_node || 'auto';
	let ipv6_proxy = (options.ipv6_proxy === true || options.ipv6_proxy === 1 || options.ipv6_proxy === '1');

	let inbounds = [
		{
			type: 'tproxy',
			tag: 'tproxy-in',
			listen: '::',
			listen_port: tproxy_port
		},
		{
			type: 'mixed',
			tag: 'mixed-in',
			listen: '::',
			listen_port: mixed_port
		},
		{
			type: 'direct',
			tag: 'dns-in',
			listen: '::',
			listen_port: 6450
		}
	];

	if (options.mode === 'tun') {
		inbounds = [
			{
				type: 'tun',
				tag: 'tun-in',
				interface_name: 'tun0',
				address: ipv6_proxy ? [
					'172.19.0.1/30',
					'fdfe:dcba:9876::1/126'
				] : [
					'172.19.0.1/30'
				],
				mtu: 9000,
				auto_route: true,
				strict_route: false,
				stack: 'mixed',
				endpoint_independent_nat: true
			},
			{
				type: 'mixed',
				tag: 'mixed-in',
				listen: '::',
				listen_port: mixed_port
			},
			{
				type: 'direct',
				tag: 'dns-in',
				listen: '::',
				listen_port: 6450
			}
		];
	}

	let outbounds = [];

	// Collect proxy node tags
	let node_tags = [];
	for (let n in nodes) {
		if (n && n.tag) {
			push(node_tags, n.tag);
		}
	}

	// 1. selector outbound: proxy
	let selector_outbounds = [];
	if (length(node_tags) > 0) {
		push(selector_outbounds, 'auto');
		for (let tag in node_tags) {
			push(selector_outbounds, tag);
		}
	}
	push(selector_outbounds, 'direct');

	let selected_default = 'direct';
	if (length(node_tags) > 0) {
		selected_default = 'auto';
		for (let s in selector_outbounds) {
			if (s === default_node) {
				selected_default = default_node;
				break;
			}
		}
	}

	push(outbounds, {
		type: 'selector',
		tag: 'proxy',
		outbounds: selector_outbounds,
		default: selected_default,
		interrupt_exist_connections: true
	});

	// 2. urltest outbound: auto (only if proxy nodes exist)
	if (length(node_tags) > 0) {
		let urltest_outbounds = [];
		for (let n in nodes) {
			if (n && n.tag) {
				if (options.has_ipv6 === false && n.server && index(n.server, ':') >= 0) {
					continue;
				}
				push(urltest_outbounds, n.tag);
			}
		}
		if (length(urltest_outbounds) === 0) {
			for (let tag in node_tags) {
				push(urltest_outbounds, tag);
			}
		}
		push(outbounds, {
			type: 'urltest',
			tag: 'auto',
			outbounds: urltest_outbounds,
			url: 'https://cp.cloudflare.com/generate_204',
			interval: '1m',
			tolerance: 40
		});
	}

	// 3. User proxy nodes (deep-clone so callers/nodes.json are never mutated)
	for (let n in nodes) {
		if (n && n.tag) {
			let ob = json(sprintf('%J', n));
			if (ob.type === 'hysteria2' || ob.type === 'tuic') {
				if (ob.tls) {
					delete ob.tls.fragment;
					delete ob.tls.record_fragment;
					delete ob.tls.fragment_fallback_delay;
				}
				if (ob.up_mbps !== null && ob.up_mbps <= 0) delete ob.up_mbps;
				if (ob.down_mbps !== null && ob.down_mbps <= 0) delete ob.down_mbps;
				if (ob.type === 'hysteria2') {
					let sp = parser.normalize_hy2_server_ports(ob.server_ports, ob.server_port);
					if (length(sp) > 0) {
						ob.server_ports = sp;
						delete ob.server_port;
						if (!ob.hop_interval) ob.hop_interval = '45s';
					}
				}
			}
			push(outbounds, ob);
		}
	}

	// 4. Default standard outbounds
	push(outbounds, {
		type: 'direct',
		tag: 'direct'
	});

	// Rule sets
	let rule_sets = [];
	let has_ads_dom = false;
	let has_ads_ip = false;
	let has_iran_dom = false;
	let has_iran_ip = false;

	if (block_ads) {
		if (util.read_file('/etc/singbox/rules/ads-merged-domains.srs')) {
			push(rule_sets, {
				type: 'local',
				tag: 'ads-merged-domains',
				format: 'binary',
				path: '/etc/singbox/rules/ads-merged-domains.srs'
			});
			has_ads_dom = true;
		}
		if (util.read_file('/etc/singbox/rules/ads-merged-ips.srs')) {
			push(rule_sets, {
				type: 'local',
				tag: 'ads-merged-ips',
				format: 'binary',
				path: '/etc/singbox/rules/ads-merged-ips.srs'
			});
			has_ads_ip = true;
		}
	}

	if (bypass_iran) {
		if (util.read_file('/etc/singbox/rules/iran-all-domains.srs')) {
			push(rule_sets, {
				type: 'local',
				tag: 'iran-all-domains',
				format: 'binary',
				path: '/etc/singbox/rules/iran-all-domains.srs'
			});
			has_iran_dom = true;
		}
		if (util.read_file('/etc/singbox/rules/iran-all-ips.srs')) {
			push(rule_sets, {
				type: 'local',
				tag: 'iran-all-ips',
				format: 'binary',
				path: '/etc/singbox/rules/iran-all-ips.srs'
			});
			has_iran_ip = true;
		}
	}

	// Route rules (deterministic 1.14+ order: dns-in hijack -> sniff -> dns protocol hijack -> ipv6 reject -> private/bypass)
	let rules = [
		{
			inbound: ['dns-in'],
			action: 'hijack-dns'
		},
		{
			action: 'sniff'
		},
		{
			protocol: 'dns',
			action: 'hijack-dns'
		}
	];

	if (!ipv6_proxy && options.dns_strategy !== 'prefer_ipv6') {
		push(rules, {
			ip_version: 6,
			action: 'reject'
		});
	}

	push(rules, {
		ip_is_private: true,
		outbound: 'direct'
	});
	push(rules, {
		ip_cidr: [
			'127.0.0.0/8',
			'::1/128',
			'10.0.0.0/8',
			'172.16.0.0/12',
			'192.168.0.0/16',
			'169.254.0.0/16',
			'224.0.0.0/4',
			'240.0.0.0/4'
		],
		outbound: 'direct'
	});

	if (block_ads) {
		let ad_sets = [];
		if (has_ads_dom) push(ad_sets, 'ads-merged-domains');
		if (has_ads_ip) push(ad_sets, 'ads-merged-ips');
		if (length(ad_sets) > 0) {
			push(rules, {
				rule_set: ad_sets,
				action: 'reject'
			});
		}
	}

	if (options.custom_direct_domains && length(options.custom_direct_domains) > 0) {
		let d_doms = split(trim(options.custom_direct_domains), /[,\s]+/);
		if (length(d_doms) > 0) {
			push(rules, {
				domain_suffix: d_doms,
				outbound: 'direct'
			});
		}
	}

	if (options.custom_proxy_domains && length(options.custom_proxy_domains) > 0) {
		let p_doms = split(trim(options.custom_proxy_domains), /[,\s]+/);
		if (length(p_doms) > 0) {
			push(rules, {
				domain_suffix: p_doms,
				outbound: 'proxy'
			});
		}
	}

	if (bypass_iran) {
		let ir_sets = [];
		if (has_iran_dom) push(ir_sets, 'iran-all-domains');
		if (has_iran_ip) push(ir_sets, 'iran-all-ips');
		if (length(ir_sets) > 0) {
			push(rules, {
				rule_set: ir_sets,
				outbound: 'direct'
			});
		}
	}

	let dns_rules = [];

	// 1. Ad blocking rule in DNS (NXDOMAIN prevents Android/Chrome REFUSED fallback to external DoH)
	if (block_ads && has_ads_dom) {
		push(dns_rules, {
			rule_set: ['ads-merged-domains'],
			action: 'predefined',
			rcode: 'NXDOMAIN'
		});
	}

	// 2. Custom direct domains in DNS
	if (options.custom_direct_domains && length(options.custom_direct_domains) > 0) {
		let d_doms = split(trim(options.custom_direct_domains), /[,\s]+/);
		if (length(d_doms) > 0) {
			if (ipv6_proxy && options.has_ipv6 === false) {
				push(dns_rules, {
					domain_suffix: d_doms,
					query_type: ['AAAA'],
					action: 'predefined',
					rcode: 'NOERROR'
				});
			}
			push(dns_rules, {
				domain_suffix: d_doms,
				server: 'direct-dns'
			});
		}
	}

	// 3. Custom proxy domains in DNS
	if (options.custom_proxy_domains && length(options.custom_proxy_domains) > 0) {
		let p_doms = split(trim(options.custom_proxy_domains), /[,\s]+/);
		if (length(p_doms) > 0) {
			push(dns_rules, {
				domain_suffix: p_doms,
				server: 'remote-dns'
			});
		}
	}

	// 4. Domestic Iran domains in DNS
	if (bypass_iran && has_iran_dom) {
		if (ipv6_proxy && options.has_ipv6 === false) {
			push(dns_rules, {
				rule_set: ['iran-all-domains'],
				query_type: ['AAAA'],
				action: 'predefined',
				rcode: 'NOERROR'
			});
		}
		push(dns_rules, {
			rule_set: ['iran-all-domains'],
			server: 'direct-dns'
		});
	}
	if (ipv6_proxy && options.has_ipv6 === false) {
		push(dns_rules, {
			domain_suffix: ['.ir', '.lan', '.local'],
			query_type: ['AAAA'],
			action: 'predefined',
			rcode: 'NOERROR'
		});
	}
	push(dns_rules, {
		domain_suffix: ['.ir', '.lan', '.local'],
		server: 'direct-dns'
	});

	let dns_servers = [];

	// 1. Remote DNS (DoH for proxy resolution)
	let remote_dns_val = options.remote_dns || 'https://1.1.1.1/dns-query';
	if (options.custom_remote_dns && length(trim(options.custom_remote_dns)) > 0) {
		remote_dns_val = trim(options.custom_remote_dns);
	}

	if (match(remote_dns_val, /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/)) {
		remote_dns_val = 'https://' + remote_dns_val + '/dns-query';
	}

	let remote_dns_server = {
		tag: 'remote-dns',
		type: 'https',
		server: '1.1.1.1',
		server_port: 443,
		path: '/dns-query',
		detour: 'proxy',
		domain_resolver: 'direct-dns'
	};

	if (index(remote_dns_val, 'http') === 0) {
		let clean = replace(remote_dns_val, /^https?:\/\//, '');
		let p_path = split(clean, '/');
		let host_port = p_path[0];
		let path = length(p_path) > 1 ? ('/' + join('/', slice(p_path, 1))) : '/dns-query';
		let hp = split(host_port, ':');
		let host = hp[0];
		let port = length(hp) > 1 ? int(hp[1]) : 443;
		remote_dns_server.server = host;
		remote_dns_server.server_port = port;
		remote_dns_server.path = path;
		remote_dns_server.type = 'https';
		if (!match(host, /^[0-9\.]+$/) && !match(host, /^[0-9a-fA-F:]+$/)) {
			remote_dns_server.tls = {
				enabled: true,
				server_name: host
			};
		}
	} else if (index(remote_dns_val, 'udp://') === 0) {
		let clean = replace(remote_dns_val, /^udp:\/\//, '');
		let p = split(clean, ':');
		remote_dns_server.type = 'udp';
		remote_dns_server.server = p[0];
		remote_dns_server.server_port = length(p) > 1 ? int(p[1]) : 53;
		delete remote_dns_server.path;
	} else if (index(remote_dns_val, 'tcp://') === 0) {
		let clean = replace(remote_dns_val, /^tcp:\/\//, '');
		let p = split(clean, ':');
		remote_dns_server.type = 'tcp';
		remote_dns_server.server = p[0];
		remote_dns_server.server_port = length(p) > 1 ? int(p[1]) : 53;
		delete remote_dns_server.path;
	} else if (length(remote_dns_val) > 0) {
		let p = split(remote_dns_val, ':');
		remote_dns_server.type = 'udp';
		remote_dns_server.server = p[0];
		remote_dns_server.server_port = length(p) > 1 ? int(p[1]) : 53;
		delete remote_dns_server.path;
	}
	push(dns_servers, remote_dns_server);

	// 2. Direct DNS (Domestic & local via direct WAN)
	let direct_dns_val = options.direct_dns || 'local';
	if (options.custom_direct_dns && length(trim(options.custom_direct_dns)) > 0) {
		direct_dns_val = trim(options.custom_direct_dns);
	}

	let direct_dns_server = {
		tag: 'direct-dns',
		type: 'udp',
		server: '192.168.100.1',
		server_port: 53
	};

	if (direct_dns_val === 'local' || direct_dns_val === 'Local' || direct_dns_val === 'wan' || direct_dns_val === 'WAN') {
		let auto_resolv = util.read_file('/tmp/resolv.conf.d/resolv.conf.auto');
		let detected_ip = null;
		if (auto_resolv) {
			let m = match(auto_resolv, /nameserver\s+([0-9\.]+)/);
			if (m && length(m) > 1 && m[1] !== '127.0.0.1') {
				detected_ip = m[1];
			}
		}
		if (detected_ip) {
			let cached_dns = trim(util.read_file('/etc/singbox/last_dns') || '');
			if (cached_dns !== detected_ip) {
				util.write_file('/etc/singbox/last_dns', detected_ip);
			}
		} else {
			let last_dns = trim(util.read_file('/etc/singbox/last_dns') || '');
			if (match(last_dns, /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) && last_dns !== '127.0.0.1') {
				detected_ip = last_dns;
			}
		}
		direct_dns_server.server = detected_ip || '192.168.100.1';
		direct_dns_server.type = 'udp';
		direct_dns_server.server_port = 53;
	} else {
		let clean_direct = replace(direct_dns_val, /^udp:\/\//, '');
		let p = split(clean_direct, ':');
		direct_dns_server.type = 'udp';
		direct_dns_server.server = p[0];
		direct_dns_server.server_port = length(p) > 1 ? int(p[1]) : 53;
	}
	push(dns_servers, direct_dns_server);

	// Ensure direct DNS server itself routes directly (prevents looping or proxying direct-dns)
	if (direct_dns_server.server && direct_dns_server.server !== '127.0.0.1') {
		let is_ipv6 = index(direct_dns_server.server, ':') >= 0;
		push(rules, {
			ip_cidr: [ direct_dns_server.server + (is_ipv6 ? '/128' : '/32') ],
			outbound: 'direct'
		});
	}

	// Prevent double-proxy stalls on iOS and QUIC UDP 443 bufferbloat
	push(rules, {
		domain_suffix: [
			'mask.icloud.com',
			'mask-h2.icloud.com',
			'apple-relay.fastly-edge.com',
			'apple-relay.cloudflare.com'
		],
		action: 'reject'
	});
	push(rules, {
		port: 443,
		network: 'udp',
		action: 'reject'
	});

	// Final match rule
	push(rules, {
		outbound: 'proxy'
	});

	let dns_strat = options.dns_strategy || 'prefer_ipv4';
	if (ipv6_proxy && dns_strat === 'ipv4_only') {
		dns_strat = 'prefer_ipv4';
	} else if (!ipv6_proxy && options.has_ipv6 === false) {
		dns_strat = 'ipv4_only';
	}

	let mem_prof = parser.resolve_memory_profile(options.mem_total_mb);
	let is_log_disabled = (options.log_enabled === false || options.log_enabled === '0' || options.log_level === 'off');
	let conf = {
		log: {
			disabled: is_log_disabled,
			level: is_log_disabled ? 'panic' : (options.log_level || 'warn'),
			timestamp: true
		},
		experimental: {
			cache_file: {
				enabled: true,
				path: '/tmp/singbox_cache.db'
			},
			clash_api: {
				external_controller: '127.0.0.1:' + clash_api_port,
				external_ui: 'ui',
				secret: ''
			},
			debug: {
				gc_percent: mem_prof.gc_percent,
				memory_limit: mem_prof.memory_limit
			}
		},
		dns: {
			servers: dns_servers,
			rules: dns_rules,
			final: 'remote-dns',
			strategy: dns_strat,
			cache_capacity: 4096
		},
		inbounds: inbounds,
		outbounds: outbounds,
		route: {
			default_domain_resolver: 'direct-dns',
			default_mark: 8228,
			rule_set: rule_sets,
			rules: rules,
			auto_detect_interface: true
		}
	};

	return conf;
};
