#!/usr/bin/env python3
"""
Test suite per pyt.py - Tool Python per system administration
"""

import unittest
import os
import sys
import json
import shutil
import tempfile
import subprocess
from unittest import mock
from io import StringIO

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)

import pyt


class TestPytHelpers(unittest.TestCase):
    """Test per funzioni helper e variabili globali."""

    def test_pyt_Timestamp_format(self):
        """Verifica il formato del timestamp."""
        ts = pyt.pyt_Timestamp()
        self.assertRegex(ts, r'^\d{8}:\d{6}$')

    def test_pyt_Print_console_and_file(self):
        """Verifica che pyt_Print stampi su console e log."""
        test_string = "TEST_MESSAGE_" + pyt.pyt_Timestamp()
        captured_output = StringIO()
        old_stdout = sys.stdout
        try:
            sys.stdout = captured_output
            pyt.pyt_Print(test_string)
            output = captured_output.getvalue().strip()
            self.assertIn(test_string, output)
        finally:
            sys.stdout = old_stdout

        with open(pyt.LOG_FILE, "r", encoding="utf-8") as f:
            log_content = f.read()
            self.assertIn(test_string, log_content)

    def test_pyt_End(self):
        """Verifica che pyt_End generi il messaggio END."""
        captured_output = StringIO()
        old_stdout = sys.stdout
        try:
            sys.stdout = captured_output
            pyt.pyt_End()
            output = captured_output.getvalue().strip()
            self.assertIn("END:", output)
        finally:
            sys.stdout = old_stdout


class TestParseArgv(unittest.TestCase):
    """Test per il parsing degli argomenti."""

    def test_no_args(self):
        """Test Nessun argomento."""
        result = pyt.parse_argv(["pyt.py"])
        self.assertEqual(result, [(None, [])])

    def test_single_directive(self):
        """Test Singola direttiva senza parametri."""
        result = pyt.parse_argv(["pyt.py", "help"])
        self.assertEqual(result, [("help", [])])

    def test_single_directive_with_params(self):
        """Test Singola direttiva con parametri."""
        result = pyt.parse_argv(["pyt.py", "disk_check", "C:", "report.txt", "80"])
        self.assertEqual(result, [("disk_check", ["C:", "report.txt", "80"])])

    def test_params_with_quotes(self):
        """Test Parametri con virgolette (vengono preservati nel parsing, rimossi dopo)."""
        result = pyt.parse_argv(["pyt.py", "sync", '"config.json"'])
        self.assertEqual(result, [("sync", ['"config.json"'])])

    def test_directive_file(self):
        """Test File di direttive (@)."""
        with tempfile.NamedTemporaryFile(mode='w', delete=False, suffix='.txt') as f:
            f.write("; Commento\n")
            f.write("help\n")
            f.write("disk_check C: report.txt 80\n")
            temp_file = f.name

        try:
            result = pyt.parse_argv(["pyt.py", "@", temp_file])
            self.assertEqual(len(result), 2)
            self.assertEqual(result[0], ("help", []))
            self.assertEqual(result[1], ("disk_check", ["C:", "report.txt", "80"]))
        finally:
            os.unlink(temp_file)

    def test_directive_file_not_found(self):
        """Test File di direttive non esistente."""
        with self.assertRaises(SystemExit):
            pyt.parse_argv(["pyt.py", "@", "nonexistent.txt"])


class TestAppHelp(unittest.TestCase):
    """Test per app_help."""

    def test_help_output(self):
        """Verifica che l'help contenga le direttive principali."""
        captured_output = StringIO()
        old_stdout = sys.stdout
        try:
            sys.stdout = captured_output
            pyt.app_help()
            output = captured_output.getvalue()
        finally:
            sys.stdout = old_stdout

        self.assertIn("help", output)
        self.assertIn("doc2md", output)
        self.assertIn("md2html", output)
        self.assertIn("sync", output)
        self.assertIn("disk_check", output)
        self.assertIn("7z_ts", output)


class TestAppDoc2md(unittest.TestCase):
    """Test per app_doc2md."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()

    def tearDown(self):
        shutil.rmtree(self.temp_dir)

    @mock.patch('pyt.pypandoc', None)
    def test_pypandoc_not_installed(self):
        """Test Errore se pypandoc non è installato."""
        test_file = os.path.join(self.temp_dir, "REPL.docx")
        with open(test_file, "w") as f:
            f.write("REPL")

        with self.assertRaises(ImportError) as context:
            pyt.app_doc2md([test_file])
        self.assertIn("pypandoc", str(context.exception))

    def test_file_not_found(self):
        """Test Errore se file non esiste."""
        with self.assertRaises(FileNotFoundError):
            pyt.app_doc2md(["nonexistent.docx"])

    def test_wrong_params(self):
        """Test Errore se parametri sbagliati."""
        with self.assertRaises(ValueError):
            pyt.app_doc2md([])
        with self.assertRaises(ValueError):
            pyt.app_doc2md(["file1.docx", "file2.docx"])


class TestAppMd2html(unittest.TestCase):
    """Test per app_md2html."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()
        self.md_file = os.path.join(self.temp_dir, "REPL.md")
        self.html_file = os.path.join(self.temp_dir, "REPL.html")
        with open(self.md_file, "w", encoding="utf-8") as f:
            f.write("# Test\n\n**Hello** World\n")

    def tearDown(self):
        shutil.rmtree(self.temp_dir)

    @mock.patch('pyt.markdown', None)
    def test_markdown_not_installed(self):
        """Test Errore se markdown non è installato."""
        with self.assertRaises(ImportError):
            pyt.app_md2html([self.md_file, self.html_file])

    def test_conversion(self):
        """Test Conversione markdown in html."""
        if pyt.markdown is None:
            self.skipTest("markdown non installato")

        pyt.app_md2html([self.md_file, self.html_file])
        self.assertTrue(os.path.exists(self.html_file))

        with open(self.html_file, "r", encoding="utf-8") as f:
            html_content = f.read()
            self.assertIn("<h1>", html_content)
            self.assertIn("<strong>", html_content)

    def test_file_not_found(self):
        """Test Errore se file sorgente non esiste."""
        with self.assertRaises(FileNotFoundError):
            pyt.app_md2html(["nonexistent.md", self.html_file])

    def test_wrong_params(self):
        """Test Errore se parametri sbagliati."""
        with self.assertRaises(ValueError):
            pyt.app_md2html([self.md_file])


class TestAppMd2page(unittest.TestCase):
    """Test per app_md2page."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()
        self.md_file = os.path.join(self.temp_dir, "REPL.md")
        self.html_file = os.path.join(self.temp_dir, "REPL.html")
        with open(self.md_file, "w", encoding="utf-8") as f:
            f.write("# Test\n")

    def tearDown(self):
        shutil.rmtree(self.temp_dir)

    def test_missing_api_key(self):
        """Test Errore se OPENROUTER_API non impostata."""
        with mock.patch.dict(os.environ, {}, clear=False):
            if "OPENROUTER_API" in os.environ:
                del os.environ["OPENROUTER_API"]

            with self.assertRaises(EnvironmentError):
                pyt.app_md2page([self.md_file, self.html_file])

    def test_wrong_params(self):
        """Test Errore se parametri sbagliati."""
        with self.assertRaises(ValueError):
            pyt.app_md2page([self.md_file])


class TestAppWslExport(unittest.TestCase):
    """Test per app_wsl_export."""

    @mock.patch('pyt.os.name', 'posix')
    def test_not_windows(self):
        """Test Errore su Linux."""
        with self.assertRaises(OSError) as context:
            pyt.app_wsl_export(["container", "output.tar"])
        self.assertIn("Windows", str(context.exception))

    @mock.patch('pyt.os.name', 'nt')
    @mock.patch('pyt.subprocess.run')
    def test_wrong_params(self, mock_run):
        """Test Errore se parametri sbagliati."""
        with self.assertRaises(ValueError):
            pyt.app_wsl_export(["container"])


class TestAppVhdx2vmdk(unittest.TestCase):
    """Test per app_vhdx2vmdk."""

    @mock.patch('pyt.os.name', 'posix')
    def test_not_windows(self):
        """Test Errore su Linux."""
        with self.assertRaises(OSError):
            pyt.app_vhdx2vmdk(["input.vhdx", "output.vmdk"])

    @mock.patch('pyt.os.name', 'nt')
    def test_file_not_found(self):
        """Test Errore se file VHDX non esiste."""
        with self.assertRaises(FileNotFoundError):
            pyt.app_vhdx2vmdk(["nonexistent.vhdx", "output.vmdk", "--qemu", "qemu-img.exe"])

    @mock.patch('pyt.os.name', 'nt')
    def test_wrong_params(self):
        """Test Errore se parametri sbagliati o --qemu mancante."""
        with tempfile.NamedTemporaryFile(suffix='.vhdx', delete=False) as f:
            temp_vhdx = f.name

        try:
            with self.assertRaises(ValueError):
                pyt.app_vhdx2vmdk([temp_vhdx])
            with self.assertRaises(ValueError):
                pyt.app_vhdx2vmdk([temp_vhdx, "output.vmdk"])
        finally:
            os.unlink(temp_vhdx)


class TestAppDiskCheck(unittest.TestCase):
    """Test per app_disk_check."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()
        self.report_file = os.path.join(self.temp_dir, "report.txt")

    def tearDown(self):
        shutil.rmtree(self.temp_dir)
        flg_file = os.path.join(SCRIPT_DIR, "disk_warning.flg")
        if os.path.exists(flg_file):
            os.remove(flg_file)

    def test_wrong_params(self):
        """Test Errore se parametri sbagliati."""
        with self.assertRaises(ValueError):
            pyt.app_disk_check(["C:", "report.txt"])

    def test_disk_check_basic(self):
        """Test Controllo disco base."""
        if os.name == 'nt':
            disk = "C:"
        else:
            disk = "/"

        pyt.app_disk_check([disk, self.report_file, "95"])

        self.assertTrue(os.path.exists(self.report_file))
        with open(self.report_file, "r", encoding="utf-8") as f:
            content = f.read()
            self.assertIn("Totale:", content)
            self.assertIn("Usato:", content)
            self.assertIn("Libero:", content)


class TestAppSync(unittest.TestCase):
    """Test per app_sync."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()
        self.source_dir = os.path.join(self.temp_dir, "source")
        self.dest_dir = os.path.join(self.temp_dir, "dest")
        os.makedirs(self.source_dir)

        test_file = os.path.join(self.source_dir, "REPL.txt")
        with open(test_file, "w") as f:
            f.write("REPL content")

    def tearDown(self):
        shutil.rmtree(self.temp_dir)

    def test_config_not_found(self):
        """Test Errore se config non esiste."""
        with self.assertRaises(FileNotFoundError):
            pyt.app_sync(["nonexistent.json"])

    def test_malformed_json(self):
        """Test Errore se JSON malformato."""
        config_file = os.path.join(self.temp_dir, "bad.json")
        with open(config_file, "w") as f:
            f.write("{ invalid json }")

        with self.assertRaises(ValueError):
            pyt.app_sync([config_file])

    def test_sync_file_mode(self):
        """Test Sincronizzazione mode file."""
        config = {
            "type": "file",
            "source": self.source_dir,
            "dest": self.dest_dir,
            "mode": "mirror",
            "log": "sync_REPL.log"
        }

        config_file = os.path.join(self.temp_dir, "config.json")
        with open(config_file, "w", encoding="utf-8") as f:
            json.dump(config, f)

        pyt.app_sync([config_file])

        self.assertTrue(os.path.exists(self.dest_dir))
        test_file = os.path.join(self.dest_dir, "REPL.txt")
        self.assertTrue(os.path.exists(test_file))

    def test_sync_filesync_mode(self):
        """Test Sincronizzazione mode filesync (mirror implicito)."""
        config = {
            "type": "filesync",
            "source": self.source_dir,
            "dest": self.dest_dir,
            "log": "sync_REPL.log"
        }

        config_file = os.path.join(self.temp_dir, "config.json")
        with open(config_file, "w", encoding="utf-8") as f:
            json.dump(config, f)

        pyt.app_sync([config_file])

        self.assertTrue(os.path.exists(self.dest_dir))

    def test_sync_catalog_multiple_jobs(self):
        """Test Sincronizzazione con catalogo (multiple jobs)."""
        config = {
            "jobs": [
                {
                    "name": "job1",
                    "type": "file",
                    "source": self.source_dir,
                    "dest": self.dest_dir,
                    "mode": "mirror",
                    "log": "sync_job1.log"
                },
                {
                    "name": "job2",
                    "type": "file",
                    "source": self.source_dir,
                    "dest": self.dest_dir + "_2",
                    "mode": "mirror",
                    "log": "sync_job2.log"
                }
            ]
        }

        config_file = os.path.join(self.temp_dir, "config.json")
        with open(config_file, "w", encoding="utf-8") as f:
            json.dump(config, f)

        pyt.app_sync([config_file])

        self.assertTrue(os.path.exists(self.dest_dir))
        self.assertTrue(os.path.exists(self.dest_dir + "_2"))

    def test_sync_copies_dotfiles_and_overwrites_readonly(self):
        """Test I file ._* e con punti si copiano; dest read-only sovrascritta."""
        import stat
        with open(os.path.join(self.source_dir, "._res.dat"), "w") as f:
            f.write("nuovo")
        with open(os.path.join(self.source_dir, "archive.tar.gz"), "w") as f:
            f.write("dots")
        os.makedirs(self.dest_dir)
        old_file = os.path.join(self.dest_dir, "._res.dat")
        with open(old_file, "w") as f:
            f.write("vecchio")
        os.chmod(old_file, stat.S_IREAD)

        config = {
            "type": "file",
            "source": self.source_dir,
            "dest": self.dest_dir,
            "mode": "mirror",
            "log": "sync_REPL.log"
        }
        config_file = os.path.join(self.temp_dir, "config.json")
        with open(config_file, "w", encoding="utf-8") as f:
            json.dump(config, f)

        pyt.app_sync([config_file])

        with open(old_file, "r") as f:
            self.assertEqual(f.read(), "nuovo")
        self.assertTrue(os.path.exists(os.path.join(self.dest_dir, "archive.tar.gz")))


class TestAppSyncScript(unittest.TestCase):
    """Test per app_sync_script."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()
        self.output_script = os.path.join(self.temp_dir, "sync.cmd")

    def tearDown(self):
        shutil.rmtree(self.temp_dir)

    @mock.patch('pyt.os.name', 'posix')
    def test_not_windows(self):
        """Test Errore su Linux."""
        with self.assertRaises(OSError):
            pyt.app_sync_script([])

    @mock.patch('pyt.os.name', 'nt')
    def test_default_params(self):
        """Test Parametri default."""
        pyt.app_sync_script([])

        script_path = os.path.join(SCRIPT_DIR, "admin_sync_script.cmd")
        self.assertTrue(os.path.exists(script_path))

        with open(script_path, "r", encoding="utf-8") as f:
            content = f.read()
            self.assertIn("@echo off", content)
            self.assertIn("robocopy", content)
            self.assertIn("/MIR", content)

        os.remove(script_path)

    @mock.patch('pyt.os.name', 'nt')
    def test_custom_params(self):
        """Test Parametri custom."""
        pyt.app_sync_script([r"\\server\share", "Z:", self.output_script])

        self.assertTrue(os.path.exists(self.output_script))

        with open(self.output_script, "r", encoding="utf-8") as f:
            content = f.read()
            self.assertIn(r"\\server\share", content)
            self.assertIn("Z:", content)

    @mock.patch('pyt.os.name', 'nt')
    def test_with_sync_folders_env(self):
        """Test Con variabile SYNC_FOLDERS."""
        with mock.patch.dict(os.environ, {"SYNC_FOLDERS": "folder1 folder2"}):
            pyt.app_sync_script([r"\\server\share", "Z:", self.output_script])

        with open(self.output_script, "r", encoding="utf-8") as f:
            content = f.read()
            self.assertIn("folder1", content)
            self.assertIn("folder2", content)


class TestExpandRobocopyVars(unittest.TestCase):
    """Test per _expand_robocopy_vars."""

    def test_expand_cd(self):
        """Test Espansione ${CD}."""
        current_dir = r"C:\Users\Test"
        result = pyt._expand_robocopy_vars("${CD}\\folder", {}, "action1", current_dir)
        self.assertEqual(result, r"C:\Users\Test\folder")

    def test_expand_a(self):
        """Test Espansione ${A}."""
        result = pyt._expand_robocopy_vars("path/to/${A}", {}, "copy_files", r"C:\test")
        self.assertEqual(result, "path/to/copy_files")

    def test_expand_setting(self):
        """Test Espansione ${S:NOME_SETTING}."""
        settings = {"github": r"D:\Github", "name": "myproject"}
        result = pyt._expand_robocopy_vars("${S:GITHUB}\\${S:NAME}", settings, "action1", r"C:\test")
        self.assertEqual(result, r"D:\Github\myproject")

    def test_expand_setting_case_insensitive(self):
        """Test Espansione setting case-insensitive."""
        settings = {"GitHub": r"D:\Github"}
        result = pyt._expand_robocopy_vars("${S:github}", settings, "action1", r"C:\test")
        self.assertEqual(result, r"D:\Github")

    def test_expand_multiple_vars(self):
        """Test Espansione multipla di variabili."""
        settings = {"dest": "backup"}
        current_dir = r"C:\Projects"
        text = "${CD}\\${A}\\${S:DEST}"
        result = pyt._expand_robocopy_vars(text, settings, "sync_job", current_dir)
        self.assertEqual(result, r"C:\Projects\sync_job\backup")

    def test_expand_no_vars(self):
        """Test Stringa senza variabili."""
        result = pyt._expand_robocopy_vars("static/path", {}, "action1", r"C:\test")
        self.assertEqual(result, "static/path")

    def test_expand_mixed_content(self):
        """Test Contenuto misto con variabili e testo statico."""
        settings = {"name": "project"}
        result = pyt._expand_robocopy_vars("C:\\${S:NAME}_backup\\${A}_files", settings, "copy", r"C:\test")
        self.assertEqual(result, "C:\\project_backup\\copy_files")

    def test_expand_non_string(self):
        """Test Valore non stringa."""
        result = pyt._expand_robocopy_vars(123, {}, "action1", r"C:\test")
        self.assertEqual(result, 123)

    def test_expand_nested_settings(self):
        """Test Impostazioni nested con chiavi diverse."""
        settings = {"name": "app", "version": "1.0", "github": "Z:\\Repo"}
        text = "${S:GITHUB}\\${S:NAME}_v${S:VERSION}\\${A}"
        result = pyt._expand_robocopy_vars(text, settings, "deploy", r"C:\work")
        self.assertEqual(result, "Z:\\Repo\\app_v1.0\\deploy")


class TestAppRobocopy(unittest.TestCase):
    """Test per app_robocopy."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()
        self.source_dir = os.path.join(self.temp_dir, "source")
        self.dest_dir = os.path.join(self.temp_dir, "dest")
        os.makedirs(self.source_dir)

        self.test_file = os.path.join(self.source_dir, "REPL.txt")
        with open(self.test_file, "w") as f:
            f.write("REPL content")

        self.log_file = os.path.join(self.temp_dir, "robocopy.log")

    def tearDown(self):
        shutil.rmtree(self.temp_dir)

    def test_config_not_found(self):
        """Test Errore se config non esiste."""
        with self.assertRaises(FileNotFoundError):
            pyt.app_robocopy(["nonexistent.json"])

    def test_malformed_json(self):
        """Test Errore se JSON malformato."""
        config_file = os.path.join(self.temp_dir, "bad.json")
        with open(config_file, "w") as f:
            f.write("{ invalid }")

        with self.assertRaises(ValueError):
            pyt.app_robocopy([config_file])

    def test_missing_settings(self):
        """Test Errore se manca settings."""
        config = {
            "actions": {
                "action1": {
                    "path_source": self.source_dir,
                    "path_dest": self.dest_dir,
                    "files": ["REPL.txt"]
                }
            }
        }

        config_file = os.path.join(self.temp_dir, "config.json")
        with open(config_file, "w") as f:
            json.dump(config, f)

        with self.assertRaises(ValueError):
            pyt.app_robocopy([config_file])

    def test_missing_actions(self):
        """Test Errore se manca actions."""
        config = {
            "settings": {
                "log": self.log_file,
                "err.exit": False
            }
        }

        config_file = os.path.join(self.temp_dir, "config.json")
        with open(config_file, "w") as f:
            json.dump(config, f)

        with self.assertRaises(ValueError):
            pyt.app_robocopy([config_file])

    def test_missing_log_in_settings(self):
        """Test Errore se manca log in settings."""
        config = {
            "settings": {
                "err.exit": False
            },
            "actions": {}
        }

        config_file = os.path.join(self.temp_dir, "config.json")
        with open(config_file, "w") as f:
            json.dump(config, f)

        with self.assertRaises(ValueError):
            pyt.app_robocopy([config_file])

    def test_robocopy_overwrite_mode(self):
        """Test Copia mode overwrite."""
        config = {
            "settings": {
                "log": self.log_file,
                "err.exit": False
            },
            "actions": {
                "copy_REPL": {
                    "path_source": self.source_dir,
                    "path_dest": self.dest_dir,
                    "mode": "overwrite",
                    "files": ["REPL.txt"]
                }
            }
        }

        config_file = os.path.join(self.temp_dir, "config.json")
        with open(config_file, "w", encoding="utf-8") as f:
            json.dump(config, f)

        pyt.app_robocopy([config_file])

        dest_file = os.path.join(self.dest_dir, "REPL.txt")
        self.assertTrue(os.path.exists(dest_file))

        with open(self.log_file, "r", encoding="utf-8") as f:
            log_content = f.read()
            self.assertIn("COPIATO", log_content)

    def test_robocopy_old_mode(self):
        """Test Copia mode old (rinomina file esistente in .old)."""
        os.makedirs(self.dest_dir)
        dest_file = os.path.join(self.dest_dir, "REPL.txt")
        with open(dest_file, "w") as f:
            f.write("old content")

        config = {
            "settings": {
                "log": self.log_file,
                "err.exit": False
            },
            "actions": {
                "copy_REPL": {
                    "path_source": self.source_dir,
                    "path_dest": self.dest_dir,
                    "mode": "old",
                    "files": ["REPL.txt"]
                }
            }
        }

        config_file = os.path.join(self.temp_dir, "config.json")
        with open(config_file, "w", encoding="utf-8") as f:
            json.dump(config, f)

        pyt.app_robocopy([config_file])

        self.assertTrue(os.path.exists(dest_file))
        self.assertTrue(os.path.exists(dest_file + ".old"))

    def test_robocopy_with_wildcard(self):
        """Test Copia con wildcard."""
        for i in range(3):
            with open(os.path.join(self.source_dir, f"file{i}.txt"), "w") as f:
                f.write(f"content {i}")

        config = {
            "settings": {
                "log": self.log_file,
                "err.exit": False
            },
            "actions": {
                "copy_wildcard": {
                    "path_source": self.source_dir,
                    "path_dest": self.dest_dir,
                    "mode": "overwrite",
                    "files": ["*.txt"]
                }
            }
        }

        config_file = os.path.join(self.temp_dir, "config.json")
        with open(config_file, "w", encoding="utf-8") as f:
            json.dump(config, f)

        pyt.app_robocopy([config_file])

        for i in range(3):
            self.assertTrue(os.path.exists(os.path.join(self.dest_dir, f"file{i}.txt")))

    def test_robocopy_source_not_found(self):
        """Test Errore se sorgente non esiste."""
        config = {
            "settings": {
                "log": self.log_file,
                "err.exit": False
            },
            "actions": {
                "copy_REPL": {
                    "path_source": "nonexistent_path",
                    "path_dest": self.dest_dir,
                    "mode": "overwrite",
                    "files": ["REPL.txt"]
                }
            }
        }

        config_file = os.path.join(self.temp_dir, "config.json")
        with open(config_file, "w", encoding="utf-8") as f:
            json.dump(config, f)

        pyt.app_robocopy([config_file])

        with open(self.log_file, "r", encoding="utf-8") as f:
            log_content = f.read()
            self.assertIn("ERRORE", log_content)

    def test_robocopy_err_exit_true(self):
        """Test Err.exit true solleva eccezione."""
        config = {
            "settings": {
                "log": self.log_file,
                "err.exit": True
            },
            "actions": {
                "copy_REPL": {
                    "path_source": "nonexistent_path",
                    "path_dest": self.dest_dir,
                    "mode": "overwrite",
                    "files": ["REPL.txt"]
                }
            }
        }

        config_file = os.path.join(self.temp_dir, "config.json")
        with open(config_file, "w", encoding="utf-8") as f:
            json.dump(config, f)

        with self.assertRaises(FileNotFoundError):
            pyt.app_robocopy([config_file])


class TestApp7zTs(unittest.TestCase):
    """Test per app_7z_ts."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()
        self.test_folder = os.path.join(self.temp_dir, "test_folder")
        os.makedirs(self.test_folder)

        test_file = os.path.join(self.test_folder, "REPL.txt")
        with open(test_file, "w") as f:
            f.write("REPL content")

    def tearDown(self):
        shutil.rmtree(self.temp_dir)

    def test_folder_not_found(self):
        """Test Errore se cartella non esiste."""
        with self.assertRaises(FileNotFoundError):
            pyt.app_7z_ts(["nonexistent_folder"])

    def test_wrong_params(self):
        """Test Errore se parametri sbagliati."""
        with self.assertRaises(ValueError):
            pyt.app_7z_ts([])
        with self.assertRaises(ValueError):
            pyt.app_7z_ts([self.test_folder, "extra1", "extra2"])

    @mock.patch('pyt.shutil.which', return_value=None)
    @mock.patch('pyt.os.name', 'nt')
    def test_7z_not_found(self, mock_which):
        """Test Errore se 7z non trovato."""
        with mock.patch.dict(os.environ, {}, clear=True):
            with self.assertRaises(FileNotFoundError) as context:
                pyt.app_7z_ts([self.test_folder])
            self.assertIn("7z", str(context.exception))


class TestAppRightlist(unittest.TestCase):
    """Test per app_rightlist."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()
        self.source_dir = os.path.join(self.temp_dir, "source")
        self.check_dir = os.path.join(self.temp_dir, "check")
        os.makedirs(os.path.join(self.source_dir, "comune"))
        os.makedirs(os.path.join(self.check_dir, "comune"))
        with open(os.path.join(self.source_dir, "comune", "uguale.txt"), "w") as f:
            f.write("x")
        with open(os.path.join(self.check_dir, "comune", "uguale.txt"), "w") as f:
            f.write("x")
        with open(os.path.join(self.source_dir, "solo_sorg.txt"), "w") as f:
            f.write("x")
        with open(os.path.join(self.check_dir, "solo_dest.txt"), "w") as f:
            f.write("y")
        os.makedirs(os.path.join(self.check_dir, "nuova_cartella"))

    def tearDown(self):
        shutil.rmtree(self.temp_dir)

    def test_wrong_params(self):
        """Test Errore se parametri diversi da 3."""
        with self.assertRaises(ValueError):
            pyt.app_rightlist([])
        with self.assertRaises(ValueError):
            pyt.app_rightlist([self.source_dir, self.check_dir])
        with self.assertRaises(ValueError):
            pyt.app_rightlist([self.source_dir, self.check_dir, "out.txt", "extra"])

    def test_missing_dirs(self):
        """Test Errore se sorgente o verifica non esistono."""
        out = os.path.join(self.temp_dir, "out.txt")
        with self.assertRaises(FileNotFoundError):
            pyt.app_rightlist([os.path.join(self.temp_dir, "nosrc"), self.check_dir, out])
        with self.assertRaises(FileNotFoundError):
            pyt.app_rightlist([self.source_dir, os.path.join(self.temp_dir, "nochk"), out])

    def test_lists_only_missing_in_source(self):
        """Test Elenca solo voci di check assenti in source, con path assoluti."""
        out = os.path.join(self.temp_dir, "out.txt")
        pyt.app_rightlist([self.source_dir, self.check_dir, out])

        with open(out, "r", encoding="utf-8") as f:
            lines = [ln.rstrip("\n") for ln in f]

        exp_file = "FILE " + os.path.join(self.check_dir, "solo_dest.txt")
        exp_dir = "DIR " + os.path.join(self.check_dir, "nuova_cartella")
        self.assertIn(exp_file, lines)
        self.assertIn(exp_dir, lines)
        self.assertTrue(all(os.path.isabs(ln.split(None, 1)[1]) for ln in lines))
        self.assertFalse(any("solo_sorg.txt" in ln for ln in lines))
        self.assertFalse(any("uguale.txt" in ln for ln in lines))

    def test_prunes_directory_cycles(self):
        """Test Potatura alias/junction (stessa identita' dev,ino): termina senza loop."""
        out = os.path.join(self.temp_dir, "out_cycle.txt")

        class _FakeStat:
            def __init__(self, st):
                self.st_dev = st.st_dev
                self.st_ino = 424242

        real_stat = os.stat

        def fake_stat(p):
            st = real_stat(p)
            if os.path.basename(p) in ("source", "check"):
                return _FakeStat(st)
            return st

        with mock.patch.object(pyt.os, "stat", side_effect=fake_stat):
            pyt.app_rightlist([self.source_dir, self.temp_dir, out])

        self.assertTrue(os.path.exists(out))


class TestAppDelfiles(unittest.TestCase):
    """Test per app_delfiles."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()
        self.base_dir = os.path.join(self.temp_dir, "base")
        os.makedirs(os.path.join(self.base_dir, "sub", "nested"))
        with open(os.path.join(self.base_dir, "a.txt"), "w") as f:
            f.write("a")
        with open(os.path.join(self.base_dir, "sub", "b.txt"), "w") as f:
            f.write("b")
        with open(os.path.join(self.base_dir, "noprefix.txt"), "w") as f:
            f.write("n")
        os.makedirs(os.path.join(self.base_dir, "plain_dir"))
        with open(os.path.join(self.base_dir, "keep.txt"), "w") as f:
            f.write("keep")

    def tearDown(self):
        shutil.rmtree(self.temp_dir)

    def test_wrong_params(self):
        """Test Errore se parametri diversi da 1."""
        with self.assertRaises(ValueError):
            pyt.app_delfiles([])
        with self.assertRaises(ValueError):
            pyt.app_delfiles(["a", "b"])

    def test_missing_list(self):
        """Test Errore se la lista non esiste."""
        with self.assertRaises(FileNotFoundError):
            pyt.app_delfiles([os.path.join(self.temp_dir, "nolist.txt")])

    def test_deletes_files_first_then_dirs(self):
        """Test Cancella FILE poi DIR dai path assoluti, interpreta righe senza prefisso."""
        list_file = os.path.join(self.temp_dir, "lista.txt")
        with open(list_file, "w", encoding="utf-8") as f:
            f.write(f"FILE {os.path.join(self.base_dir, 'a.txt')}\n")
            f.write(f"DIR {os.path.join(self.base_dir, 'sub')}\n")
            f.write(f"{os.path.join(self.base_dir, 'noprefix.txt')}\n")
            f.write(f"{os.path.join(self.base_dir, 'plain_dir')}\n")
            f.write(f"FILE {os.path.join(self.base_dir, 'mancante.txt')}\n")

        pyt.app_delfiles([list_file])

        self.assertFalse(os.path.exists(os.path.join(self.base_dir, "a.txt")))
        self.assertFalse(os.path.exists(os.path.join(self.base_dir, "sub")))
        self.assertFalse(os.path.exists(os.path.join(self.base_dir, "noprefix.txt")))
        self.assertFalse(os.path.exists(os.path.join(self.base_dir, "plain_dir")))
        self.assertTrue(os.path.exists(os.path.join(self.base_dir, "keep.txt")))

    def test_no_base_restriction(self):
        """Test Senza base: cancella qualsiasi path assoluto in lista."""
        evil = os.path.join(self.temp_dir, "evil.txt")
        with open(evil, "w") as f:
            f.write("evil")
        list_file = os.path.join(self.temp_dir, "lista.txt")
        with open(list_file, "w", encoding="utf-8") as f:
            f.write(f"FILE {evil}\n")

        pyt.app_delfiles([list_file])

        self.assertFalse(os.path.exists(evil))


class TestAppReqdoc(unittest.TestCase):
    """Test per app_reqdoc."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()
        self.req_file = os.path.join(self.temp_dir, "requirements_X64.txt")
        with open(self.req_file, "w", encoding="utf-8") as f:
            f.write("# commento\n")
            f.write("\n")
            f.write("fakelib==1.2.3\n")
            f.write("otherlib>=2.0\n")
            f.write("-r extra.txt\n")
            f.write("missinglib==9.9.9\n")

    def tearDown(self):
        shutil.rmtree(self.temp_dir)

    def _fake_dist(self, name):
        dist = mock.Mock()
        dist.version = "1.2.3-inst"
        meta = {"Summary": "Fake summary", "Home-page": "https://example.REPL",
                "Project-URL": []}
        dist.metadata.get.side_effect = lambda k, d=None: meta.get(k, d)
        dist.metadata.get_all.return_value = []
        dist.requires = ["depone>=1.0; python_version>'3.8'", "deptwo"]
        return dist

    def test_wrong_params(self):
        """Test Errore se parametri diversi da 1."""
        with self.assertRaises(ValueError):
            pyt.app_reqdoc([])
        with self.assertRaises(ValueError):
            pyt.app_reqdoc(["a", "b"])

    def test_missing_file(self):
        """Test Errore se requirements non esiste."""
        with self.assertRaises(FileNotFoundError):
            pyt.app_reqdoc([os.path.join(self.temp_dir, "nodice.txt")])

    def test_documents_with_local_metadata(self):
        """Test Tabella md da metadata locali, online saltato senza requests."""
        with mock.patch("importlib.metadata.distribution") as mock_dist, \
             mock.patch.object(pyt, "requests", None):
            def _dist(name):
                if name == "missinglib":
                    raise pyt.importlib.metadata.PackageNotFoundError()
                return self._fake_dist(name)
            mock_dist.side_effect = _dist
            pyt.app_reqdoc([self.req_file])

        out_file = os.path.join(self.temp_dir, "requirements_X64.md")
        self.assertTrue(os.path.exists(out_file))
        with open(out_file, "r", encoding="utf-8") as f:
            content = f.read()
        self.assertIn("| Libreria | Versione | Scopo | Dipendenze | Home-page |", content)
        self.assertIn("Fake summary", content)
        self.assertIn("depone>=1.0, deptwo", content)
        self.assertIn("missinglib", content)
        self.assertIn("9.9.9", content)

    def test_enriches_from_pypi(self):
        """Test Arricchimento via PyPI quando i metadata locali mancano."""
        fake_resp = mock.Mock()
        fake_resp.status_code = 200
        fake_resp.json.return_value = {"info": {
            "summary": "PyPI summary", "home_page": "https://pypi.REPL/x",
            "requires_dist": ["req-a"], "version": "9.9.9"}}
        fake_requests = mock.Mock()
        fake_requests.get.return_value = fake_resp

        with mock.patch("importlib.metadata.distribution",
                        side_effect=pyt.importlib.metadata.PackageNotFoundError()), \
             mock.patch.object(pyt, "requests", fake_requests):
            pyt.app_reqdoc([self.req_file])

        out_file = os.path.join(self.temp_dir, "requirements_X64.md")
        with open(out_file, "r", encoding="utf-8") as f:
            content = f.read()
        self.assertIn("PyPI summary", content)
        self.assertIn("req-a", content)
        fake_requests.get.assert_called()


class TestAppPodman(unittest.TestCase):
    """Test per app_podman."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()
        self.cfg_file = os.path.join(self.temp_dir, "podman.json")

    def tearDown(self):
        shutil.rmtree(self.temp_dir)

    def _write_cfg(self, obj):
        with open(self.cfg_file, "w", encoding="utf-8") as f:
            json.dump(obj, f)

    def _cp(self, returncode=0, stdout="", stderr=""):
        return subprocess.CompletedProcess(args=[], returncode=returncode,
                                           stdout=stdout, stderr=stderr)

    def test_wrong_params(self):
        """Test Errore se parametri diversi da 1."""
        with self.assertRaises(ValueError):
            pyt.app_podman([])
        with self.assertRaises(ValueError):
            pyt.app_podman(["a", "b"])

    def test_missing_file(self):
        """Test Errore se config non esiste."""
        with self.assertRaises(FileNotFoundError):
            pyt.app_podman([os.path.join(self.temp_dir, "nodice.json")])

    def test_malformed_json(self):
        """Test Errore se JSON malformato."""
        with open(self.cfg_file, "w", encoding="utf-8") as f:
            f.write("{ invalid")
        with self.assertRaises(ValueError):
            pyt.app_podman([self.cfg_file])

    def test_top_not_dict(self):
        """Test Errore se il JSON non e' un oggetto a sezioni."""
        self._write_cfg(["not", "dict"])
        with self.assertRaises(ValueError):
            pyt.app_podman([self.cfg_file])

    def test_split_volume_spec(self):
        """Test Split volume con/senza drive Windows."""
        self.assertEqual(pyt._split_volume_spec("C:\\dir\\x"), ("C:\\dir\\x", None))
        self.assertEqual(pyt._split_volume_spec("C:\\dir:/data"), ("C:\\dir", "/data"))
        self.assertEqual(pyt._split_volume_spec("./rel:/data"), ("./rel", "/data"))
        self.assertEqual(pyt._split_volume_spec("rel"), ("rel", None))

    def test_parse_port_spec(self):
        """Test Validazione porta host:container."""
        self.assertEqual(pyt._parse_port_spec("8080:80"), ("8080", "80"))
        with self.assertRaises(ValueError):
            pyt._parse_port_spec("8080")
        with self.assertRaises(ValueError):
            pyt._parse_port_spec("abc:80")

    def test_cstart_creates_container(self):
        """Test cstart completo: macchina ok, volume creato, run con -v e -p."""
        vol = os.path.join(self.temp_dir, "voldata")
        self._write_cfg({"web": {
            "command": "cstart",
            "volume": vol + ":/data",
            "image": "img:REPL",
            "name": "web",
            "porta_host": "8080:80",
            "machine": "m1"}})
        calls = []

        def fake_run(cmd, **kw):
            calls.append(cmd)
            if cmd[:3] == ["podman", "machine", "list"]:
                return self._cp(0, '[{"Name": "m1", "Running": true}]')
            if cmd[:2] == ["podman", "ps"]:
                return self._cp(0, "")
            if cmd[:2] == ["podman", "run"]:
                return self._cp(0, "abc123def456\n")
            return self._cp(0, "")

        with mock.patch.object(pyt.subprocess, "run", side_effect=fake_run):
            pyt.app_podman([self.cfg_file])

        self.assertTrue(os.path.isdir(vol))
        run_cmds = [c for c in calls if c[:2] == ["podman", "run"]]
        self.assertEqual(len(run_cmds), 1)
        rc = run_cmds[0]
        self.assertIn("-d", rc)
        self.assertIn("web", rc)
        self.assertIn("img:REPL", rc)
        self.assertIn(f"{vol}:/data", rc)
        self.assertIn("8080:80", rc)

    def test_running_container_skipped(self):
        """Test Container gia' attivo: skip senza run."""
        self._write_cfg({"web": {"command": "cstart", "image": "img:t", "name": "web"}})
        calls = []

        def fake_run(cmd, **kw):
            calls.append(cmd)
            if cmd[:2] == ["podman", "ps"]:
                return self._cp(0, "web Up 2 hours\n")
            return self._cp(0, "")

        with mock.patch.object(pyt.subprocess, "run", side_effect=fake_run):
            pyt.app_podman([self.cfg_file])

        self.assertFalse(any(c[:2] == ["podman", "run"] for c in calls))

    def test_unsupported_command_skipped(self):
        """Test Command diverso da cstart: skip senza chiamate podman."""
        self._write_cfg({"web": {"command": "cstop", "image": "img:t", "name": "web"}})
        with mock.patch.object(pyt.subprocess, "run") as m:
            pyt.app_podman([self.cfg_file])
        m.assert_not_called()

    def test_missing_keys_error(self):
        """Test Chiavi image/name mancanti: errore di sezione senza podman."""
        self._write_cfg({"web": {"command": "cstart", "name": "web"}})
        with mock.patch.object(pyt.subprocess, "run") as m:
            pyt.app_podman([self.cfg_file])
        m.assert_not_called()

    def test_machine_created_when_missing(self):
        """Test Macchina mancante: init + start prima del run."""
        self._write_cfg({"web": {"command": "cstart", "image": "img:t",
                                 "name": "web", "machine": "m9"}})
        calls = []

        def fake_run(cmd, **kw):
            calls.append(cmd)
            if cmd[:3] == ["podman", "machine", "list"]:
                return self._cp(0, "[]")
            if cmd[:2] == ["podman", "ps"]:
                return self._cp(0, "")
            return self._cp(0, "ok\n")

        with mock.patch.object(pyt.subprocess, "run", side_effect=fake_run):
            pyt.app_podman([self.cfg_file])

        flat = [" ".join(c) for c in calls]
        self.assertTrue(any("machine init m9" in s for s in flat))
        self.assertTrue(any("machine start m9" in s for s in flat))


class TestAppForm(unittest.TestCase):
    """Test per app_form (delega a pyt_form, mockato)."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()
        self.form_file = os.path.join(self.temp_dir, "f.json")
        with open(self.form_file, "w", encoding="utf-8") as f:
            json.dump({"config": {"mode": "TUI"}}, f)

    def tearDown(self):
        shutil.rmtree(self.temp_dir)

    def test_wrong_params(self):
        """Test Errore se parametri diversi da 1."""
        with self.assertRaises(ValueError):
            pyt.app_form([])
        with self.assertRaises(ValueError):
            pyt.app_form(["a", "b"])

    def test_missing_file(self):
        """Test Errore se file non esiste."""
        with self.assertRaises(FileNotFoundError):
            pyt.app_form([os.path.join(self.temp_dir, "nodice.json")])

    def test_delegates_to_pyt_form(self):
        """Test Chiama pyt_form.run_form e logga WRITE."""
        fake = mock.Mock()
        fake.run_form.return_value = os.path.join(self.temp_dir, "f_results.json")
        with mock.patch.dict(sys.modules, {"pyt_form": fake}):
            pyt.app_form([self.form_file])
        fake.run_form.assert_called_once_with(self.form_file, pyt.pyt_Print, pyt.pyt_Timestamp)


class TestPytFormValidate(unittest.TestCase):
    """Unit su pyt_form.validate_form."""

    def _base(self):
        return {
            "config": {"mode": "TUI"},
            "win": {"type": "WINDOW", "title": "W", "width": 40, "height": 10},
            "lay": {"type": "LAYOUT", "title": "L", "x": 1, "y": 1, "width": 30, "height": 6},
            "btnx": {"type": "BUTTON", "layout": "lay", "value": "Esci", "action": "EXIT"},
        }

    def test_minimal_valid(self):
        """Test Form minimo valido."""
        pyt_form.validate_form(self._base())

    def test_no_config(self):
        """Test config obbligatoria."""
        d = self._base()
        del d["config"]
        with self.assertRaises(ValueError):
            pyt_form.validate_form(d)

    def test_bad_mode(self):
        """Test mode invalido."""
        d = self._base()
        d["config"] = {"mode": "SMS"}
        with self.assertRaises(ValueError):
            pyt_form.validate_form(d)

    def test_webform_alias_ok(self):
        """Test WEBFORM accettato come alias."""
        d = self._base()
        d["config"] = {"mode": "WEBFORM"}
        pyt_form.validate_form(d)
        self.assertEqual(pyt_form.normalize_mode(d["config"]), "WEB")

    def test_bad_id(self):
        """Test Id non alfanumerico."""
        d = self._base()
        d["no-id"] = {"type": "TEXT", "layout": "lay", "value": "x"}
        with self.assertRaises(ValueError):
            pyt_form.validate_form(d)

    def test_unknown_type(self):
        """Test Type ignoto."""
        d = self._base()
        d["z"] = {"type": "FROBNIC"}
        with self.assertRaises(ValueError):
            pyt_form.validate_form(d)

    def test_missing_layout_ref(self):
        """Test Layout inesistente."""
        d = self._base()
        d["t"] = {"type": "TEXT", "layout": "nolay", "value": "x"}
        with self.assertRaises(ValueError):
            pyt_form.validate_form(d)

    def test_no_exit(self):
        """Test Almeno un EXIT richiesto."""
        d = self._base()
        d["btnx"] = {"type": "BUTTON", "layout": "lay", "value": "Vai", "action": "EXEC",
                     "command": "c"}
        d["c"] = {"type": "COMMAND", "cmdline": "echo x", "wait": True}
        with self.assertRaises(ValueError):
            pyt_form.validate_form(d)

    def test_exec_needs_command_or_default(self):
        """Test EXEC senza command ne' config.cmdline."""
        d = self._base()
        d["b"] = {"type": "BUTTON", "layout": "lay", "value": "Vai"}
        with self.assertRaises(ValueError):
            pyt_form.validate_form(d)

    def test_default_command_from_config(self):
        """Test Default command da config.cmdline."""
        d = self._base()
        d["config"] = {"mode": "TUI", "cmdline": "echo dflt", "wait": False}
        d["b"] = {"type": "BUTTON", "layout": "lay", "value": "Vai"}
        pyt_form.validate_form(d)
        self.assertEqual(pyt_form.resolve_command(d, d["config"], d["b"]), ("echo dflt", False))

    def test_label_and_list_rules(self):
        """Test Regole LABEL e LIST."""
        d = self._base()
        d["l"] = {"type": "LABEL", "layout": "lay", "caption": "C", "size": 0, "position": "LEFT"}
        with self.assertRaises(ValueError):
            pyt_form.validate_form(d)
        d["l"] = {"type": "LABEL", "layout": "lay", "caption": "C", "size": 5, "position": "UP"}
        with self.assertRaises(ValueError):
            pyt_form.validate_form(d)
        d["l"] = {"type": "LABEL", "layout": "lay", "caption": "C", "size": 5, "position": "LEFT"}
        d["s"] = {"type": "LIST", "layout": "lay", "options": [], "value": ""}
        with self.assertRaises(ValueError):
            pyt_form.validate_form(d)
        d["s"] = {"type": "LIST", "layout": "lay", "options": ["a", "b"], "value": "z"}
        with self.assertRaises(ValueError):
            pyt_form.validate_form(d)
        d["s"] = {"type": "LIST", "layout": "lay", "options": ["a", "b"], "value": ""}
        pyt_form.validate_form(d)


class TestPytFormRenderRun(unittest.TestCase):
    """Unit su render/run/write di pyt_form."""

    def _objs(self):
        return {
            "win": {"type": "WINDOW", "title": "W", "width": 40, "height": 12},
            "lay": {"type": "LAYOUT", "title": "L", "x": 1, "y": 1, "width": 30, "height": 8},
            "lbl": {"type": "LABEL", "layout": "lay", "caption": "Ciao", "size": 10, "position": "CENTER"},
            "txt": {"type": "TEXT", "layout": "lay", "value": "v0"},
            "lst": {"type": "LIST", "layout": "lay", "options": ["a", "b"], "value": ""},
            "b1": {"type": "BUTTON", "layout": "lay", "value": "Vai", "command": "c", "action": "EXEC"},
            "b2": {"type": "BUTTON", "layout": "lay", "value": "Esci", "action": "EXIT"},
            "c": {"type": "COMMAND", "cmdline": "echo hi", "wait": True},
        }

    def test_render_contains_all(self):
        """Test Render con caption allineata e riga LIST."""
        objs = self._objs()
        theme, _ = pyt_form.get_theme(objs)
        out = pyt_form.render_form(objs, theme, use_color=False)
        self.assertIn("W", out)
        self.assertIn("Ciao", out)
        self.assertIn("[txt]", out)
        self.assertIn("(1) Vai", out)
        self.assertIn("(2) Esci", out)
        self.assertIn("a | b", out)

    def test_align(self):
        """Test Allineamento LABEL."""
        self.assertEqual(pyt_form._align("ab", 5, "LEFT"), "ab   ")
        self.assertEqual(pyt_form._align("ab", 5, "RIGHT"), "   ab")
        self.assertEqual(pyt_form._align("ab", 5, "CENTER"), "  ab ")

    def test_run_loop_edits_and_exit(self):
        """Test Loop: modifica TEXT/LIST, EXEC con subprocess mockato, EXIT."""
        objs = self._objs()
        theme, _ = pyt_form.get_theme(objs)
        events = []
        inputs = iter(["txt=nuovo", "lst=b", "lst=z", "1", "2"])
        cp = subprocess.CompletedProcess(args=[], returncode=0, stdout="ok\n", stderr="")
        with mock.patch.object(pyt_form.subprocess, "run", return_value=cp) as m:
            vals = pyt_form.run_loop(objs, theme, lambda s: None, lambda: "T",
                                     events.append, input_fn=lambda p="": next(inputs))
        self.assertEqual(vals["txt"], "nuovo")
        self.assertEqual(vals["lst"], "b")
        self.assertEqual(vals["b2"], "Esci")
        self.assertEqual(vals["b1"], "Vai")
        m.assert_called_once()
        joined = "\n".join(events)
        self.assertIn("TEXT_CHANGED txt", joined)
        self.assertIn("BUTTON_PRESSED", joined)
        self.assertIn("COMMAND_EXIT_CODE", joined)
        self.assertIn("FORM_END", joined)

    def test_write_results(self):
        """Test Scrittura results con null."""
        d = tempfile.mkdtemp()
        try:
            out = os.path.join(d, "r.json")
            self.assertEqual(pyt_form.write_results(out, {"a": "x", "b": None}), out)
            with open(out, encoding="utf-8") as f:
                self.assertEqual(json.load(f), {"a": "x", "b": None})
        finally:
            shutil.rmtree(d)

    def test_default_theme(self):
        """Test Theme di default quando assente."""
        objs = {"win": {"type": "WINDOW", "title": "W", "width": 40, "height": 10}}
        theme, defaulted = pyt_form.get_theme(objs)
        self.assertTrue(defaulted)
        self.assertEqual(theme["fg"], "default")


class TestEseguiDirettive(unittest.TestCase):
    """Test per esegui_direttive."""

    def test_help_directive(self):
        """Test Direttiva help."""
        captured_output = StringIO()
        old_stdout = sys.stdout
        try:
            sys.stdout = captured_output
            pyt.esegui_direttive([("help", [])])
            output = captured_output.getvalue()
        finally:
            sys.stdout = old_stdout

        self.assertIn("help", output)

    def test_unknown_directive(self):
        """Test Direttiva sconosciuta."""
        captured_output = StringIO()
        old_stdout = sys.stdout
        try:
            sys.stdout = captured_output
            pyt.esegui_direttive([("unknown_directive", [])])
            output = captured_output.getvalue()
        finally:
            sys.stdout = old_stdout

        self.assertIn("Errore", output)
        self.assertIn("non riconosciuta", output)


class TestNormalizePath(unittest.TestCase):
    """Test per _normalize_path."""

    @mock.patch('pyt.os.name', 'nt')
    def test_windows_unc_path(self):
        """Test Normalizzazione UNC path su Windows."""
        result = pyt._normalize_path("//server/share")
        self.assertEqual(result, "\\\\server\\share")

    @mock.patch('pyt.os.name', 'nt')
    def test_windows_mixed_slashes(self):
        """Test Normalizzazione mixed slashes su Windows."""
        result = pyt._normalize_path("C:/Users/Test")
        self.assertEqual(result, "C:\\Users\\Test")

    @mock.patch('pyt.os.name', 'posix')
    def test_linux_path(self):
        """Test Percorso Linux (non modificato)."""
        result = pyt._normalize_path("/home/user/REPL")
        self.assertEqual(result, "/home/user/REPL")


class TestIntegration(unittest.TestCase):
    """Test di integrazione per pyt.py."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()

    def tearDown(self):
        shutil.rmtree(self.temp_dir)

    def test_full_sync_workflow(self):
        """Test Workflow completo di sincronizzazione."""
        source = os.path.join(self.temp_dir, "source")
        dest = os.path.join(self.temp_dir, "dest")
        os.makedirs(source)

        for i in range(3):
            with open(os.path.join(source, f"file{i}.txt"), "w") as f:
                f.write(f"content {i}")

        config = {
            "type": "file",
            "source": source,
            "dest": dest,
            "mode": "mirror",
            "log": "integration_REPL.log"
        }

        config_file = os.path.join(self.temp_dir, "config.json")
        with open(config_file, "w", encoding="utf-8") as f:
            json.dump(config, f)

        pyt.app_sync([config_file])

        self.assertTrue(os.path.exists(dest))
        for i in range(3):
            self.assertTrue(os.path.exists(os.path.join(dest, f"file{i}.txt")))

    def test_robocopy_full_workflow(self):
        """Test Workflow completo robocopy."""
        source = os.path.join(self.temp_dir, "source")
        dest = os.path.join(self.temp_dir, "dest")
        os.makedirs(source)

        test_files = ["file1.txt", "file2.txt", "subfolder/file3.txt"]
        for tf in test_files:
            full_path = os.path.join(source, tf)
            os.makedirs(os.path.dirname(full_path), exist_ok=True)
            with open(full_path, "w") as f:
                f.write(f"content of {tf}")

        config = {
            "settings": {
                "log": "robocopy_integration.log",
                "err.exit": False
            },
            "actions": {
                "full_copy": {
                    "path_source": source,
                    "path_dest": dest,
                    "mode": "overwrite",
                    "files": ["*.txt", "subfolder/*.txt"]
                }
            }
        }

        config_file = os.path.join(self.temp_dir, "config.json")
        with open(config_file, "w", encoding="utf-8") as f:
            json.dump(config, f)

        pyt.app_robocopy([config_file])

        self.assertTrue(os.path.exists(os.path.join(dest, "file1.txt")))
        self.assertTrue(os.path.exists(os.path.join(dest, "file2.txt")))


if __name__ == "__main__":
    unittest.main(verbosity=2)
