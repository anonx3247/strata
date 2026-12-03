// An agent with two tools: Claude, asked about a sum and a note, calls them and answers as it writes.
// `strata run --file examples/agent.strata` needs ANTHROPIC_API_KEY in the environment (read through `Process`, never stored); `test` runs the loop offline against mock models.

from std.agent use Model, Message, Tool, AgentError, Content, Text, ToolCall,
  ToolResult, Chunk, TextChunk, End, Stream, Agent, User, run, run_streamed,
  claude, system, user, text_of

from std.json use Object, Integer, stringify

from std.io use Console, Recorder, recorder

from std.net use Net

from std.process use Process

/// Replies from a script, one per turn, and keeps what it was sent.
mock Scripted = { replies: List[Message], seen: List[List[Message]] = [] }

fn main(
  net: Net,
  process: Process,
  mut console: Console,
) -> Result[(), AgentError] {
  mut model := claude(net, process)!
  mut conversation := [system(
    "Use the tools for arithmetic and notes. Answer in one short sentence.",
  ), user("What is 1234 + 4321, and what does the note `door` say?")]
  done := run_streamed(
    mut model,
    mut conversation,
    tools(Dict { "door": "the code is 0451" }),
    5,
    mut console,
    false,
  )!
  console.print("")
  console.print(f"{len(done)} messages")
  Ok(())
}

fn tools(notes: Dict[String, String]) -> List[Tool] {
  [add, note.with(notes)]
}

/// Adds two integers.
derive Tool for
fn add(a: Int, b: Int) -> Result[Int, String] {
  Ok(a + b)
}

/// The note saved under `key`.
derive Tool(bind: notes) for
fn note(notes: Dict[String, String], key: String) -> Result[String, String] {
  match get(notes, key) {
    Some(n) => Ok(n),
    None => Err(f"no note named {key}"),
  }
}

impl Model for Scripted {
  fn response(
    mut self,
    conversation: List[Message],
    tools: List[Tool],
  ) -> Result[Message, AgentError] {
    mut self.seen.push(conversation)
    k := len(self.seen) - 1
    if k < len(self.replies) {
      Ok(self.replies[k])
    } else {
      Ok(Message { role: Agent, content: [Text("out of script")] })
    }
  }

  fn stream(mut self, conversation: List[Message], tools: List[Tool]) -> Stream {
    match mut self.response(conversation, tools) {
      Ok(m) => Stream.of(
        m.content.map(
            c -> match c {
              Text(t) => TextChunk(t),
              _ => TextChunk(""),
            },
          )
          + [End(m)],
      ),
      Err(e) => Stream.of([e]),
    }
  }
}

fn call(id: String, name: String, a: Int, b: Int) -> Content {
  ToolCall {
    id,
    name,
    input: Object([("a", Integer(a)), ("b", Integer(b))]),
  }
}

test "a tool call, its result sent back, then the answer" {
  mut m := Scripted { replies: [Message { role: Agent, content: [
    Text("Let me add."),
    call("t1", "add", 2, 40),
    call("t2", "mul", 1, 1),
  ] }, Message { role: Agent, content: [Text("It is 42.")] }] }
  mut talk := [user("What is 2 + 40?")]
  r := run(mut m, mut talk, tools(Dict {}), 5)
  assert r is Ok
  match r {
    Ok(conversation) => {
      assert len(conversation) == 4
      assert text_of(conversation[3]) == "It is 42."
      assert conversation[2].content == [
        ToolResult { id: "t1", output: "42", failed: false },
        ToolResult {
          id: "t2",
          output: "there is no tool named `mul`",
          failed: true,
        },
      ]
    },
    Err(_) => (),
  }
}

test "a streamed reply is written as it comes" {
  mut m := Scripted { replies: [Message {
    role: Agent,
    content: [Text("Hello, "), Text("world.")],
  }] }
  mut out := recorder([])
  mut talk := [user("hi")]
  r := run_streamed(mut m, mut talk, tools(Dict {}), 2, mut out, false)
  assert r is Ok
  assert out.out == "Hello, world."
}

test "the schema comes from the parameters" {
  t := tools(Dict {})
  assert t[0].name() == "add"
  assert t[0].description() == "Adds two integers."
  assert stringify(t[0].schema()) == "{\"type\":\"object\",\"properties\":{\"a\":{\"type\":\"integer\"},\"b\":{\"type\":\"integer\"}},\"required\":[\"a\",\"b\"]}"
  assert stringify(t[1].schema()) == "{\"type\":\"object\",\"properties\":{\"key\":{\"type\":\"string\"}},\"required\":[\"key\"]}"
}

test "a bound tool uses what `with` gave" {
  t := note.with(Dict { "door": "0451" })
  assert t.name() == "note"
  assert t.call(Object([("key", std.json.Text("door"))])) == Ok("\"0451\"")
  assert t.call(Object([("key", std.json.Text("gate"))])) == Err("no note named gate")
  assert t.call(Object([])) is Err
}

test "a model that keeps calling tools runs out of turns" {
  again := Message { role: Agent, content: [call("t", "add", 1, 1)] }
  mut m := Scripted { replies: [again, again, again] }
  mut talk := [user("loop")]
  assert run(mut m, mut talk, tools(Dict {}), 3) is Err
}
