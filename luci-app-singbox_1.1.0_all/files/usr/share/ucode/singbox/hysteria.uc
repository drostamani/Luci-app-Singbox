import * as util from 'singbox.util';

export function gen_hysteria_client(server, port, auth, obfs, socks_port) {
	let yaml = 'server: ' + server + ':' + port + '\n' +
		'auth: ' + auth + '\n' +
		'socks5:\n  listen: 127.0.0.1:' + socks_port + '\n' +
		'fastOpen: true\n' +
		'lazy: true\n';
	if (obfs) {
		yaml += 'obfs:\n  type: salamander\n  salamander:\n    password: ' + obfs + '\n';
	}
	return yaml;
};
