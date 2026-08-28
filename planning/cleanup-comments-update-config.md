# Clean up the comments and update cluade config

As the title suggests- we need to go through the codebase and cleanup the comments. 

## Clean up definition

There are a couple of requirements that vary based on the comment found. 

1. If the comment is giant- It should be reduced to a much smaller size or removed alltogether. If we remove the comment alltogether- the contents of the comment should be added to the ".claude\rules" configurations. 
- Use your better judgement- if you have questions, ask. 
- Not all comments need their own file in ".claude\rules". You can group them by issue, topic, functionality, ect. For instance- if we have multiple comments about the compatability between RadArchery and Lethal Stealth- we should just have 1 config document for that. 

2. Keep comments short and sweet- they should be no more than 100 characters. If you need to reference documentation in the comment- do not use file paths- just put the file name. 

3. Minimal Inline Comments: Use one-line summaries only for non-obvious decisions, constraints, or workarounds.  Avoid narrating the code (e.g., "loop over users") or restating types/signatures.

4. Key Principle: Code should explain how it works; comments should only explain why a non-obvious decision was made.

## Create a new slash command that will cleanup comments

It should use the above as guidelines and it should run whenever we are updating RadArchery on the steam workshop. 