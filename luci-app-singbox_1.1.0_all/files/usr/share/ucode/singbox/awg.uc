import * as util from 'singbox.util';

export function gen_awg_config(server, port, priv_key, pub_key, ip, jc, jmin, jmax, s1, s2, h1, h2, h3, h4) {
	let conf = {
		type: 'wireguard',
		tag: 'awg-out',
		server: server,
		server_port: port,
		private_key: priv_key,
		peer_public_key: pub_key,
		local_address: [ip],
		mtu: 1420
	};
	return conf;
};
