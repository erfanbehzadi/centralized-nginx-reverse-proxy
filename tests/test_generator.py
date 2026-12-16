import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GENERATOR = ROOT / "scripts" / "generate.py"


class InventoryValidationTests(unittest.TestCase):
    def run_validation(self, payload):
        with tempfile.TemporaryDirectory() as tmp:
            inventory = Path(tmp) / "inventory.json"
            inventory.write_text(json.dumps(payload), encoding="utf-8")
            return subprocess.run(
                [sys.executable, str(GENERATOR), "--inventory", str(inventory),
                 "--mode", "lab", "--output", str(Path(tmp) / "out"), "--validate-only"],
                text=True, capture_output=True
            )

    def test_lab_inventory_has_twenty_routes(self):
        result = subprocess.run(
            [sys.executable, str(GENERATOR), "--inventory", str(ROOT / "inventory/lab.json"),
             "--mode", "lab", "--output", str(ROOT / "build/test"), "--validate-only"],
            text=True, capture_output=True
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("20 services", result.stdout)

    def test_duplicate_domains_are_rejected(self):
        item = {"id": "one", "domain": "one.example.com", "upstream": {"host": "192.0.2.10", "port": 8080}}
        second = {"id": "two", "domain": "one.example.com", "upstream": {"host": "192.0.2.11", "port": 8080}}
        result = self.run_validation({"services": [item, second]})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Duplicate domain", result.stderr)

    def test_invalid_port_is_rejected(self):
        item = {"id": "one", "domain": "one.example.com", "upstream": {"host": "192.0.2.10", "port": 70000}}
        result = self.run_validation({"services": [item]})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("port", result.stderr)

    def test_invalid_host_injection_is_rejected(self):
        item = {"id": "one", "domain": "one.example.com", "upstream": {"host": "192.0.2.10;return 200", "port": 8080}}
        result = self.run_validation({"services": [item]})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Invalid", result.stderr)

    def test_production_inventory_guard_rejects_reserved_examples(self):
        inventory = ROOT / "inventory" / "production.example.json"
        result = subprocess.run(
            [sys.executable, str(ROOT / "scripts" / "validate-production-inventory.py"), str(inventory)],
            text=True, capture_output=True
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("documentation-only", result.stderr)

    def test_server_tokens_is_defined_once_for_gateway(self):
        config_files = [
            ROOT / "nginx" / "nginx.conf",
            ROOT / "nginx" / "templates" / "00-gateway-global.conf",
        ]
        directives = [
            line.strip()
            for path in config_files
            for line in path.read_text(encoding="utf-8").splitlines()
            if line.strip().startswith("server_tokens ")
        ]
        self.assertEqual(directives, ["server_tokens off;"])


if __name__ == "__main__":
    unittest.main()
