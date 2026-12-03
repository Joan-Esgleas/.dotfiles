pragma Singleton
// Runs commands for the menus' buttons
import QtQuick
import Quickshell
import Quickshell.Io
import qs

Singleton {
    id: root

    // Run args (an array, no shell). done(stdout) is called when it ends.
    // input: a line of text for its stdin. It travels in the environment, not in the
    // command line, so a Wi-Fi password doesn't show up in the process list.
    function run(args, done, input) {
        let command = args
        const env = {}
        if (input !== undefined && input !== null) {
            command = ["sh", "-c", 'printf "%s\\n" "$QS_INPUT" | "$@"', "sh"].concat(args)
            env.QS_INPUT = input
        }
        const p = proc.createObject(root, { command: command, environment: env, done: done ?? null })
        p.running = true
    }

    // A script from scripts/ with its arguments
    function script(name, args, done, input) {
        run([Config.script(name)].concat(args ?? []), done, input)
    }

    // Start something that outlives the shell (apps, settings windows)
    function detached(args) {
        Quickshell.execDetached(args)
    }

    Component {
        id: proc

        Process {
            id: p
            property var done: null

            stdout: StdioCollector {
                onStreamFinished: {
                    if (p.done)
                        p.done(text)
                    p.destroy()
                }
            }
        }
    }
}
