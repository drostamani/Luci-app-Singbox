import * as fs from 'fs';

let _tmp_seq = 0;

export function file_exists(file_path) {
	let fp = fs.open(file_path, 'r');
	if (!fp) return false;
	fp.close();
	return true;
};

export function file_sig(file_path) {
	try {
		let st = fs.stat(file_path);
		if (st && st.type === 'file') {
			return '' + (st.size || 0) + ':' + (st.mtime || 0);
		}
	} catch (e) {}
	return '';
};

export function read_file(file_path) {
	let fp = fs.open(file_path, 'r');
	if (!fp) return null;
	let content = fp.read('all');
	fp.close();
	return content;
};

export function write_file(file_path, content) {
	_tmp_seq = (_tmp_seq + 1) % 1000000;
	let tmp_path = file_path + '.tmp.' + sprintf('%d_%d', time(), _tmp_seq);
	let fp = fs.open(tmp_path, 'w');
	if (!fp) return false;
	let wrote = fp.write(content);
	let closed = fp.close();
	if (wrote === null || !closed) {
		fs.unlink(tmp_path);
		return false;
	}
	if (!fs.rename(tmp_path, file_path)) {
		fs.unlink(tmp_path);
		return false;
	}
	return true;
};

export function read_json(file_path) {
	let raw = read_file(file_path);
	if (!raw) return null;
	try {
		return json(raw);
	} catch (e) {
		return null;
	}
};

export function write_json(file_path, data) {
	let str = sprintf('%J', data);
	return write_file(file_path, str);
};

export function exec_cmd(cmd) {
	let p = fs.popen(cmd + ' 2>&1', 'r');
	if (!p) return '';
	let out = p.read('all') || '';
	p.close();
	return out;
};

export function starts_with(str, prefix) {
	if (!str || !prefix) return false;
	return index(str, prefix) === 0;
};

export function ends_with(str, suffix) {
	if (!str || !suffix) return false;
	let slen = length(suffix);
	let tlen = length(str);
	if (slen > tlen) return false;
	return substr(str, tlen - slen) === suffix;
};

export function url_decode(s) {
	if (!s) return '';
	return replace(s, /%([0-9a-fA-F]{2})/g, (match, hex_str) => {
		return chr(hexdec(hex_str));
	});
};

export function b64_safe_decode(s) {
	if (!s) return '';
	let clean = replace(trim(s), /\s+/g, '');
	clean = replace(clean, /-/g, '+');
	clean = replace(clean, /_/g, '/');
	let pad = length(clean) % 4;
	if (pad === 2) clean += '==';
	else if (pad === 3) clean += '=';
	try {
		return b64dec(clean);
	} catch (e) {
		return '';
	}
};

export function parse_query(qs) {
	let res = {};
	if (!qs) return res;
	let pairs = split(qs, '&');
	for (let p in pairs) {
		let eq = index(p, '=');
		if (eq > 0) {
			let k = url_decode(substr(p, 0, eq));
			let v = url_decode(substr(p, eq + 1));
			res[k] = v;
		}
	}
	return res;
};

export function is_safe_id(s) {
	if (!s || type(s) !== 'string') return false;
	let v = trim(s);
	return length(v) > 0 && !!match(v, /^[A-Za-z0-9_]+$/);
};

export function is_safe_port(p) {
	let s = trim('' + (p || ''));
	if (!match(s, /^[0-9]+$/)) return false;
	let n = int(s);
	return n >= 1 && n <= 65535;
};

export function sh_escape(s) {
	return replace('' + (s || ''), /'/g, "'\\''");
};

export function is_safe_host(s) {
	if (!s || type(s) !== 'string') return false;
	let v = trim(s);
	if (length(v) === 0 || length(v) > 253) return false;
	if (substr(v, 0, 1) === '-') return false;
	if (substr(v, 0, 1) === '[' && substr(v, length(v) - 1, 1) === ']') {
		v = substr(v, 1, length(v) - 2);
		if (length(v) === 0) return false;
	}
	if (index(v, ':') >= 0) {
		return !!match(v, /^[0-9a-fA-F:]+$/) && index(v, '::') >= 0 || !!match(v, /^[0-9a-fA-F]+(:[0-9a-fA-F]+){2,7}$/);
	}
	if (index(v, '..') >= 0 || substr(v, length(v) - 1, 1) === '-') return false;
	return !!match(v, /^[A-Za-z0-9][A-Za-z0-9.\-]*$/);
};

export function is_safe_host_port(s) {
	if (!s || type(s) !== 'string') return false;
	let v = trim(s);
	if (length(v) === 0 || length(v) > 260) return false;
	if (substr(v, 0, 1) === '-') return false;
	let mv6p = match(v, /^\[([0-9a-fA-F:]+)\]:([0-9]+)$/);
	if (mv6p && length(mv6p) > 2) {
		return is_safe_host(mv6p[1]) && is_safe_port(mv6p[2]);
	}
	let mv6 = match(v, /^\[([0-9a-fA-F:]+)\]$/);
	if (mv6 && length(mv6) > 1) {
		return is_safe_host(mv6[1]);
	}
	let mhp = match(v, /^([^:\[\]]+):([0-9]+)$/);
	if (mhp && length(mhp) > 2) {
		return is_safe_host(mhp[1]) && is_safe_port(mhp[2]);
	}
	return is_safe_host(v);
};
